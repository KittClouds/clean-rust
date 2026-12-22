package glasswing_tempest_a002

// Streaming Boolean Tensors (orders 1..4) + SupportLut6 (128 B exact count table).
// Zero floats, zero heap allocation, zero raw example buffer.

GW_BoolTensor12 :: struct {
	m0: i32,
	m1: [GW_D]i32,
	c2: [GW_PAIRS]i32,
}

gw_bt12_reset :: proc "contextless" (bt: ^GW_BoolTensor12) {
	bt^ = {}
}

gw_bt12_add :: proc "contextless" (bt: ^GW_BoolTensor12, x: u32, y_pm1: int) {
	bt.m0 += i32(y_pm1)
	s: [GW_D]i8
	for i in 0..<GW_D {
		si: i8 = 1 if ((x >> uint(i)) & 1) != 0 else -1
		s[i] = si
		bt.m1[i] += i32(si) * i32(y_pm1)
	}
	p := 0
	for i in 0..<GW_D {
		sy := i32(s[i]) * i32(y_pm1)
		for j in (i + 1)..<GW_D {
			bt.c2[p] += sy * i32(s[j])
			p += 1
		}
	}
}

gw_bt12_get_c2_off :: #force_inline proc "contextless" (bt: ^GW_BoolTensor12, i, j: int) -> i64 {
	return 0 if i == j else i64(bt.c2[gw_pair_index(i, j)])
}

gw_bt12_get_c2_full :: #force_inline proc "contextless" (bt: ^GW_BoolTensor12, i, j: int) -> i64 {
	return i64(bt.m0) if i == j else i64(bt.c2[gw_pair_index(i, j)])
}

// diag_mode: 0 = off_only, 1 = full, 2 = asymmetric anti-collapse (diag M0 iff ||v||_0 == 1)
gw_bt12_contract_c2 :: proc "contextless" (bt: ^GW_BoolTensor12, v: ^[GW_D]i8, out: ^[GW_D]i64, diag_mode: int) {
	use_diag := (diag_mode == 1) || (diag_mode == 2 && gw_vec_nnz(v) == 1)
	for i in 0..<GW_D {
		acc: i64 = i64(bt.m0) * i64(v[i]) if use_diag else 0
		for j in 0..<GW_D {
			if j != i && v[j] != 0 {
				acc += i64(bt.c2[gw_pair_index(i, j)]) * i64(v[j])
			}
		}
		out[i] = acc
	}
}

gw_bt12_top20_c2_energy :: proc "contextless" (bt: ^GW_BoolTensor12) -> i64 {
	top: [20]i32
	for p in 0..<GW_PAIRS {
		v := gw_iabs32(bt.c2[p])
		if v > top[19] {
			top[19] = v
			for k := 19; k > 0 && top[k] > top[k - 1]; k -= 1 {
				top[k], top[k - 1] = top[k - 1], top[k]
			}
		}
	}
	s: i64 = 0
	for k in 0..<20 {
		s += i64(top[k])
	}
	return s
}

GW_Pair_Result :: struct {
	a, b:  GW_Maj,
	valid: bool,
	score: int,
}

gw_discover_2xor :: proc "contextless" (
	bt:        ^GW_BoolTensor12,
	widths:    []int,
	mdl_pen:   int,
	diag_mode: int,
	n_seeds:   int = 16,
) -> GW_Pair_Result {
	row_e: [GW_D]i64
	order: [GW_D]int
	for i in 0..<GW_D {
		order[i] = i
		e: i64 = 0
		for j in 0..<GW_D {
			v := gw_bt12_get_c2_full(bt, i, j) if diag_mode == 1 else gw_bt12_get_c2_off(bt, i, j)
			e += gw_iabs64(v)
		}
		row_e[i] = e
	}
	for i in 1..<GW_D {
		oi := order[i]
		re := row_e[oi]
		j := i - 1
		for j >= 0 && (row_e[order[j]] < re || (row_e[order[j]] == re && order[j] > oi)) {
			order[j + 1] = order[j]
			j -= 1
		}
		order[j + 1] = oi
	}
	best: GW_Pair_Result
	best_rank: i64 = -1
	use_seeds := n_seeds if n_seeds < GW_D else GW_D
	for si in 0..<use_seeds {
		r := order[si]
		tries := 2 if diag_mode == 2 else 1
		for tr in 0..<tries {
			g0: [GW_D]i64
			for j in 0..<GW_D {
				g0[j] = gw_bt12_get_c2_full(bt, r, j) if (tr == 0 && diag_mode != 0) else gw_bt12_get_c2_off(bt, r, j)
			}
			kv, _ := gw_infer_width_mf(&g0, widths, mdl_pen)
			v, u: [GW_D]i8
			mv := gw_top_k_maj(&g0, kv, &v)
			mu: GW_Maj
			gu, gv: [GW_D]i64
			for _ in 0..<6 {
				gw_bt12_contract_c2(bt, &v, &gu, diag_mode)
				ku, _ := gw_infer_width_mf(&gu, widths, mdl_pen)
				mu = gw_top_k_maj(&gu, ku, &u)
				gw_bt12_contract_c2(bt, &u, &gv, diag_mode)
				kv2, _ := gw_infer_width_mf(&gv, widths, mdl_pen)
				mv = gw_top_k_maj(&gv, kv2, &v)
			}
			if gw_maj_eq(mu, mv) || mu.mask == 0 || mv.mask == 0 {
				continue
			}
			gw_bt12_contract_c2(bt, &v, &gu, diag_mode)
			gw_bt12_contract_c2(bt, &u, &gv, diag_mode)
			_, su := gw_infer_width_mf(&gu, widths, mdl_pen)
			_, sv := gw_infer_width_mf(&gv, widths, mdl_pen)
			ku_n := gw_vec_nnz(&u)
			kv_n := gw_vec_nnz(&v)
			tmp: [GW_D]i64
			gw_bt12_contract_c2(bt, &v, &tmp, 1)
			bilin: i64 = 0
			for i in 0..<GW_D {
				bilin += i64(u[i]) * tmp[i]
			}
			ab := gw_iabs64(bilin)
			for ab > 1_000_000_000 { ab >>= 1 }
			norm_b := (ab * ab) / i64(ku_n * kv_n)
			tail_b := norm_b / 1000
			if tail_b > 99999 { tail_b = 99999 }
			rank := i64(su + sv) * 100000 + tail_b
			if rank > best_rank {
				best_rank = rank
				best.a = mu
				best.b = mv
				if gw_maj_lt(best.b, best.a) {
					best.a, best.b = best.b, best.a
				}
				best.valid = true
				best.score = (su + sv) / 2
			}
		}
	}
	return best
}

// Compact Boolean 3-Tensor: exactly 4,144 bytes (24*4 + 2024*2)!
GW_BoolTensor3 :: struct {
	m1: [GW_D]i32,
	c3: [GW_TRIPLES]i16,
}
#assert(size_of(GW_BoolTensor3) == 4144)

gw_bt3_reset :: proc "contextless" (bt: ^GW_BoolTensor3) {
	bt^ = {}
}

gw_bt3_add :: proc "contextless" (bt: ^GW_BoolTensor3, x: u32, y_pm1: int) {
	s: [GW_D]i8
	for i in 0..<GW_D {
		si: i8 = 1 if ((x >> uint(i)) & 1) != 0 else -1
		s[i] = si
		bt.m1[i] += i32(si) * i32(y_pm1)
	}
	idx := 0
	for i in 0..<GW_D {
		si := i32(s[i]) * i32(y_pm1)
		for j in (i + 1)..<GW_D {
			sij := si * i32(s[j])
			for k in (j + 1)..<GW_D {
				bt.c3[idx] = i16(i32(bt.c3[idx]) + sij * i32(s[k]))
				idx += 1
			}
		}
	}
}

gw_bt3_get_off :: #force_inline proc "contextless" (bt: ^GW_BoolTensor3, i, j, k: int) -> i64 {
	if i == j || j == k || i == k { return 0 }
	return i64(bt.c3[gw_triple_index(i, j, k)])
}

gw_bt3_fiber :: proc "contextless" (bt: ^GW_BoolTensor3, a, b: int, out: ^[GW_D]i64) {
	for i in 0..<GW_D {
		out[i] = gw_bt3_get_off(bt, a, b, i)
	}
}

// mode: 0 = off_only, 1 = full T3, 2 = anti-collapse T3(v,w) - (v.w)*M1
gw_bt3_contract :: proc "contextless" (bt: ^GW_BoolTensor3, v, w: ^[GW_D]i8, out: ^[GW_D]i64, mode: int) {
	dot_vw: i64 = 0
	dot_v_m1: i64 = 0
	dot_w_m1: i64 = 0
	for j in 0..<GW_D {
		dot_vw   += i64(v[j]) * i64(w[j])
		dot_v_m1 += i64(v[j]) * i64(bt.m1[j])
		dot_w_m1 += i64(w[j]) * i64(bt.m1[j])
	}
	for i in 0..<GW_D { out[i] = 0 }
	for j in 0..<GW_D {
		if v[j] == 0 { continue }
		for k in 0..<GW_D {
			if w[k] == 0 || j == k { continue }
			vw := i64(v[j]) * i64(w[k])
			for i in 0..<GW_D {
				if i == j || i == k { continue }
				out[i] += i64(bt.c3[gw_triple_index(i, j, k)]) * vw
			}
		}
	}
	if mode == 1 || mode == 2 {
		for i in 0..<GW_D {
			t_ij := i64(v[i]) * (dot_w_m1 - i64(w[i]) * i64(bt.m1[i]))
			t_ik := i64(w[i]) * (dot_v_m1 - i64(v[i]) * i64(bt.m1[i]))
			out[i] += t_ij + t_ik
			if mode == 1 {
				out[i] += dot_vw * i64(bt.m1[i])
			}
		}
	}
}

GW_Triple_Result :: struct {
	a, b, c: GW_Maj,
	valid:   bool,
	score:   int,
}

@(private)
GW_PE :: struct {
	e:    i64,
	a, b: int,
}

gw_discover_3xor :: proc "contextless" (
	bt:      ^GW_BoolTensor3,
	widths:  []int,
	mdl_pen: int,
	mode:    int,
	n_seeds: int = 24,
) -> GW_Triple_Result {
	pairs: [GW_PAIRS]GW_PE
	np := 0
	for a in 0..<GW_D {
		for b in (a + 1)..<GW_D {
			e: i64 = 0
			for c in 0..<GW_D {
				e += gw_iabs64(gw_bt3_get_off(bt, a, b, c))
			}
			pairs[np] = GW_PE{e = e, a = a, b = b}
			np += 1
		}
	}
	for i in 1..<np {
		key := pairs[i]
		j := i - 1
		for j >= 0 && (pairs[j].e < key.e || (pairs[j].e == key.e && (pairs[j].a > key.a || (pairs[j].a == key.a && pairs[j].b > key.b)))) {
			pairs[j + 1] = pairs[j]
			j -= 1
		}
		pairs[j + 1] = key
	}

	best: GW_Triple_Result
	best_rank: i64 = -1
	use := n_seeds if n_seeds < np else np
	for si in 0..<use {
		a := pairs[si].a
		b := pairs[si].b
		f0, f1, f2: [GW_D]i64
		gw_bt3_fiber(bt, a, b, &f0)
		cs := 0
		for c in 1..<GW_D {
			if gw_iabs64(f0[c]) > gw_iabs64(f0[cs]) { cs = c }
		}
		gw_bt3_fiber(bt, a, cs, &f1)
		gw_bt3_fiber(bt, b, cs, &f2)
		ku, _ := gw_infer_width_mf(&f0, widths, mdl_pen)
		kv, _ := gw_infer_width_mf(&f1, widths, mdl_pen)
		kw, _ := gw_infer_width_mf(&f2, widths, mdl_pen)
		u, v, w: [GW_D]i8
		mu := gw_top_k_maj(&f0, ku, &u)
		mv := gw_top_k_maj(&f1, kv, &v)
		mw := gw_top_k_maj(&f2, kw, &w)
		gu, gv, gwv: [GW_D]i64
		for _ in 0..<6 {
			gw_bt3_contract(bt, &v, &w, &gu, mode)
			ku, _ = gw_infer_width_mf(&gu, widths, mdl_pen)
			mu = gw_top_k_maj(&gu, ku, &u)
			gw_bt3_contract(bt, &u, &w, &gv, mode)
			kv, _ = gw_infer_width_mf(&gv, widths, mdl_pen)
			mv = gw_top_k_maj(&gv, kv, &v)
			gw_bt3_contract(bt, &u, &v, &gwv, mode)
			kw, _ = gw_infer_width_mf(&gwv, widths, mdl_pen)
			mw = gw_top_k_maj(&gwv, kw, &w)
		}
		if gw_maj_eq(mu, mv) || gw_maj_eq(mv, mw) || gw_maj_eq(mu, mw) || mu.mask == 0 || mv.mask == 0 || mw.mask == 0 {
			continue
		}
		eval_mode := 0 if mode == 0 else 2
		gw_bt3_contract(bt, &v, &w, &gu, eval_mode)
		gw_bt3_contract(bt, &u, &w, &gv, eval_mode)
		gw_bt3_contract(bt, &u, &v, &gwv, eval_mode)
		_, su := gw_infer_width_mf(&gu, widths, mdl_pen)
		_, sv := gw_infer_width_mf(&gv, widths, mdl_pen)
		_, sw := gw_infer_width_mf(&gwv, widths, mdl_pen)
		mag: i64 = 0
		for i in 0..<GW_D {
			mag += i64(u[i]) * gu[i]
		}
		avg_sc := (su + sv + sw) / 3
		tail_m := gw_iabs64(mag) / 10
		if tail_m > 999 { tail_m = 999 }
		rank := i64(avg_sc) * 1000 + tail_m
		if rank > best_rank {
			best_rank = rank
			arr := [3]GW_Maj{mu, mv, mw}
			gw_sort_maj_slice(arr[:])
			best.a = arr[0]
			best.b = arr[1]
			best.c = arr[2]
			best.valid = true
			best.score = avg_sc
		}
	}
	return best
}

// ============================================================================
// Frontier 2A: Dual-Track BoolTensor3 (EXACT SAME 4,144 B footprint, 0 extra bytes!)
// From the top slice seeds (a, b):
//   - Track A (off_diag):      alternating contractions over pure T3_off
//   - Track B (anti_collapse): alternating contractions T3(., v, w) - (v.w)*M1
// Scores BOTH candidate triples strictly on the decoy-immune pure cubic metric
// |T3_off(u, v, w)| (plus pure cubic matched-filter avg_sc_off with zero M1 leakage!).
// ============================================================================
gw_discover_3xor_dual :: proc "contextless" (
	bt:      ^GW_BoolTensor3,
	widths:  []int,
	mdl_pen: int,
	n_seeds: int = 24,
) -> GW_Triple_Result {
	pairs: [GW_PAIRS]GW_PE
	np := 0
	for a in 0..<GW_D {
		for b in (a + 1)..<GW_D {
			e: i64 = 0
			for c in 0..<GW_D {
				e += gw_iabs64(gw_bt3_get_off(bt, a, b, c))
			}
			pairs[np] = GW_PE{e = e, a = a, b = b}
			np += 1
		}
	}
	for i in 1..<np {
		key := pairs[i]
		j := i - 1
		for j >= 0 && (pairs[j].e < key.e || (pairs[j].e == key.e && (pairs[j].a > key.a || (pairs[j].a == key.a && pairs[j].b > key.b)))) {
			pairs[j + 1] = pairs[j]
			j -= 1
		}
		pairs[j + 1] = key
	}

	best: GW_Triple_Result
	best_rank: i64 = -1
	use := n_seeds if n_seeds < np else np
	for si in 0..<use {
		a := pairs[si].a
		b := pairs[si].b
		f0, f1, f2: [GW_D]i64
		gw_bt3_fiber(bt, a, b, &f0)
		cs := 0
		for c in 1..<GW_D {
			if gw_iabs64(f0[c]) > gw_iabs64(f0[cs]) { cs = c }
		}
		gw_bt3_fiber(bt, a, cs, &f1)
		gw_bt3_fiber(bt, b, cs, &f2)

		tracks := [2]int{0, 2} // Track A = off_diag, Track B = anti_collapse
		for ti in 0..<2 {
			mode := tracks[ti]
			ku, _ := gw_infer_width_mf(&f0, widths, mdl_pen)
			kv, _ := gw_infer_width_mf(&f1, widths, mdl_pen)
			kw, _ := gw_infer_width_mf(&f2, widths, mdl_pen)
			u, v, w: [GW_D]i8
			mu := gw_top_k_maj(&f0, ku, &u)
			mv := gw_top_k_maj(&f1, kv, &v)
			mw := gw_top_k_maj(&f2, kw, &w)
			gu, gv, gwv: [GW_D]i64
			for _ in 0..<6 {
				gw_bt3_contract(bt, &v, &w, &gu, mode)
				ku, _ = gw_infer_width_mf(&gu, widths, mdl_pen)
				mu = gw_top_k_maj(&gu, ku, &u)
				gw_bt3_contract(bt, &u, &w, &gv, mode)
				kv, _ = gw_infer_width_mf(&gv, widths, mdl_pen)
				mv = gw_top_k_maj(&gv, kv, &v)
				gw_bt3_contract(bt, &u, &v, &gwv, mode)
				kw, _ = gw_infer_width_mf(&gwv, widths, mdl_pen)
				mw = gw_top_k_maj(&gwv, kw, &w)
			}
			if gw_maj_eq(mu, mv) || gw_maj_eq(mv, mw) || gw_maj_eq(mu, mw) || mu.mask == 0 || mv.mask == 0 || mw.mask == 0 {
				continue
			}
			// Score STRICTLY on decoy-immune pure cubic contraction T3_off (mode = 0)!
			// Normalize by width product (scale-invariant across k in {1,3,5,7,9}, zero M1 leakage!).
			gw_bt3_contract(bt, &v, &w, &gu, 0)
			gw_bt3_contract(bt, &u, &w, &gv, 0)
			gw_bt3_contract(bt, &u, &v, &gwv, 0)
			_, su := gw_infer_width_mf(&gu, widths, mdl_pen)
			_, sv := gw_infer_width_mf(&gv, widths, mdl_pen)
			_, sw := gw_infer_width_mf(&gwv, widths, mdl_pen)
			avg_sc := (su + sv + sw) / 3
			mag: i64 = 0
			for i in 0..<GW_D {
				mag += i64(u[i]) * gu[i]
			}
			abs_mag := gw_iabs64(mag)
			// Clamp before squaring to prevent i64 overflow.
			for abs_mag > 1_000_000_000 { abs_mag >>= 1 }
			denom := i64(gw_vec_nnz(&u) * gw_vec_nnz(&v) * gw_vec_nnz(&w))
			if denom < 1 { denom = 1 }
			norm_mag := (abs_mag * abs_mag) / denom
			tail := norm_mag / 100
			if tail > 9999 { tail = 9999 }
			rank := i64(avg_sc) * 10000 + tail
			if rank > best_rank {
				best_rank = rank
				arr := [3]GW_Maj{mu, mv, mw}
				gw_sort_maj_slice(arr[:])
				best.a = arr[0]
				best.b = arr[1]
				best.c = arr[2]
				best.valid = true
				best.score = avg_sc
			}
		}
	}
	return best
}

// Compact 10-output saturating/halving i8 cubic tensor bank (20,240 B total, overlays GW_TinyMoments!).
// Enables blind simultaneous pure-3XOR discovery across ALL 10 outputs inside <= 52 KiB TinyWingV5
// with zero raw-example buffer and zero consecutive-wiring assumption.
GW_T3Bank10_I8 :: struct {
	c3: [GW_L][GW_TRIPLES]i8,
}
#assert(size_of(GW_T3Bank10_I8) == 20240)

gw_t3b_reset :: proc "contextless" (tb: ^GW_T3Bank10_I8) {
	tb^ = {}
}

gw_t3b_add :: proc "contextless" (tb: ^GW_T3Bank10_I8, x: u32, y_word: u32) {
	s: [GW_D]i8
	for i in 0..<GW_D {
		s[i] = 1 if ((x >> uint(i)) & 1) != 0 else -1
	}
	ys: [GW_L]i8
	for j in 0..<GW_L {
		ys[j] = 1 if ((y_word >> uint(2 * j)) & 1) != 0 else -1
	}
	idx := 0
	for i in 0..<GW_D {
		si := i32(s[i])
		for j in (i + 1)..<GW_D {
			sij := si * i32(s[j])
			for k in (j + 1)..<GW_D {
				p := i8(sij * i32(s[k]))
				for o in 0..<GW_L {
					cur := i32(tb.c3[o][idx]) + i32(p * ys[o])
					if cur > 127 { cur = 127 }
					else if cur < -127 { cur = -127 }
					tb.c3[o][idx] = i8(cur)
				}
				idx += 1
			}
		}
	}
}

gw_t3b_extract_bt3 :: proc "contextless" (tb: ^GW_T3Bank10_I8, o: int, dst: ^GW_BoolTensor3) {
	dst.m1 = {}
	for i in 0..<GW_TRIPLES {
		dst.c3[i] = i16(tb.c3[o][i])
	}
}

// Compact Boolean 4-Tensor: exactly 22,360 bytes (4 + 276*4 + 10626*2)!
GW_BoolTensor4 :: struct {
	m0: i32,
	c2: [GW_PAIRS]i32,
	c4: [GW_QUADS]i16,
}
#assert(size_of(GW_BoolTensor4) == 22360)

gw_bt4_reset :: proc "contextless" (bt: ^GW_BoolTensor4) {
	bt^ = {}
}

gw_bt4_add :: proc "contextless" (bt: ^GW_BoolTensor4, x: u32, y_pm1: int) {
	bt.m0 += i32(y_pm1)
	s: [GW_D]i8
	for i in 0..<GW_D {
		s[i] = 1 if ((x >> uint(i)) & 1) != 0 else -1
	}
	p2 := 0
	for i in 0..<GW_D {
		sy := i32(s[i]) * i32(y_pm1)
		for j in (i + 1)..<GW_D {
			bt.c2[p2] += sy * i32(s[j])
			p2 += 1
		}
	}
	q := 0
	for i in 0..<GW_D {
		s0 := i32(s[i]) * i32(y_pm1)
		for j in (i + 1)..<GW_D {
			s1 := s0 * i32(s[j])
			for k in (j + 1)..<GW_D {
				s2 := s1 * i32(s[k])
				for l in (k + 1)..<GW_D {
					bt.c4[q] = i16(i32(bt.c4[q]) + s2 * i32(s[l]))
					q += 1
				}
			}
		}
	}
}

gw_bt4_get_off :: #force_inline proc "contextless" (bt: ^GW_BoolTensor4, a, b, c, d: int) -> i64 {
	if a == b || a == c || a == d || b == c || b == d || c == d { return 0 }
	return i64(bt.c4[gw_quad_index(a, b, c, d)])
}

gw_bt4_fiber :: proc "contextless" (bt: ^GW_BoolTensor4, a, b, c: int, out: ^[GW_D]i64) {
	for i in 0..<GW_D {
		out[i] = gw_bt4_get_off(bt, a, b, c, i)
	}
}

gw_bt4_contract :: proc "contextless" (bt: ^GW_BoolTensor4, u, v, w: ^[GW_D]i8, out: ^[GW_D]i64, use_c2_cross: bool) {
	for i in 0..<GW_D { out[i] = 0 }
	iu, iv, iw: [GW_D]int
	nu, nv, nw := 0, 0, 0
	for i in 0..<GW_D {
		if u[i] != 0 { iu[nu] = i; nu += 1 }
		if v[i] != 0 { iv[nv] = i; nv += 1 }
		if w[i] != 0 { iw[nw] = i; nw += 1 }
	}
	for a in 0..<nu {
		j := iu[a]
		for b in 0..<nv {
			k := iv[b]
			if k == j { continue }
			for c in 0..<nw {
				l := iw[c]
				if l == j || l == k { continue }
				s := i64(u[j]) * i64(v[k]) * i64(w[l])
				for i in 0..<GW_D {
					if i == j || i == k || i == l { continue }
					out[i] += i64(bt.c4[gw_quad_index(i, j, k, l)]) * s
				}
				if use_c2_cross {
					out[j] += i64(bt.c2[gw_pair_index(k, l)]) * s
					out[k] += i64(bt.c2[gw_pair_index(j, l)]) * s
					out[l] += i64(bt.c2[gw_pair_index(j, k)]) * s
				}
			}
		}
	}
}

GW_Quad_Result :: struct {
	f:     [4]GW_Maj,
	valid: bool,
	score: int,
}

@(private)
GW_QE :: struct {
	abs_v:      i16,
	a, b, c, d: u8,
}

gw_discover_4xor :: proc "contextless" (bt: ^GW_BoolTensor4, k_fixed: int, use_c2_cross: bool, n_seeds: int = 16) -> GW_Quad_Result {
	top: [32]GW_QE
	n_top := 0
	q := 0
	for a in 0..<GW_D {
		for b in (a + 1)..<GW_D {
			for c in (b + 1)..<GW_D {
				for d in (c + 1)..<GW_D {
					av := i16(gw_iabs32(i32(bt.c4[q])))
					q += 1
					if n_top < 32 || av > top[n_top - 1].abs_v {
						pos := n_top if n_top < 32 else 31
						if n_top < 32 { n_top += 1 }
						top[pos] = GW_QE{abs_v = av, a = u8(a), b = u8(b), c = u8(c), d = u8(d)}
						for pos > 0 && top[pos].abs_v > top[pos - 1].abs_v {
							top[pos], top[pos - 1] = top[pos - 1], top[pos]
							pos -= 1
						}
					}
				}
			}
		}
	}
	best: GW_Quad_Result
	best_rank: i64 = -1
	use := n_seeds if n_seeds < n_top else n_top
	vec: [4][GW_D]i8
	mf: [4]GW_Maj
	fbuf: [GW_D]i64
	for si in 0..<use {
		idxs := [4]int{int(top[si].a), int(top[si].b), int(top[si].c), int(top[si].d)}
		for m in 0..<4 {
			o: [3]int
			oc := 0
			for r in 0..<4 {
				if r != m { o[oc] = idxs[r]; oc += 1 }
			}
			gw_bt4_fiber(bt, o[0], o[1], o[2], &fbuf)
			mf[m] = gw_top_k_maj(&fbuf, k_fixed, &vec[m])
		}
		for _ in 0..<6 {
			gw_bt4_contract(bt, &vec[1], &vec[2], &vec[3], &fbuf, use_c2_cross)
			mf[0] = gw_top_k_maj(&fbuf, k_fixed, &vec[0])
			gw_bt4_contract(bt, &vec[0], &vec[2], &vec[3], &fbuf, use_c2_cross)
			mf[1] = gw_top_k_maj(&fbuf, k_fixed, &vec[1])
			gw_bt4_contract(bt, &vec[0], &vec[1], &vec[3], &fbuf, use_c2_cross)
			mf[2] = gw_top_k_maj(&fbuf, k_fixed, &vec[2])
			gw_bt4_contract(bt, &vec[0], &vec[1], &vec[2], &fbuf, use_c2_cross)
			mf[3] = gw_top_k_maj(&fbuf, k_fixed, &vec[3])
		}
		dup := false
		for i in 0..<4 {
			if mf[i].mask == 0 { dup = true }
			for j in (i + 1)..<4 {
				if gw_maj_eq(mf[i], mf[j]) { dup = true }
			}
		}
		if dup { continue }
		sc_sum := 0
		mag: i64 = 0
		for m in 0..<4 {
			o: [3]int
			oc := 0
			for r in 0..<4 {
				if r != m { o[oc] = r; oc += 1 }
			}
			gw_bt4_contract(bt, &vec[o[0]], &vec[o[1]], &vec[o[2]], &fbuf, use_c2_cross)
			sc_sum += gw_mf_score_k(&fbuf, k_fixed, 0)
			if m == 0 {
				for i in 0..<GW_D {
					mag += i64(vec[0][i]) * fbuf[i]
				}
			}
		}
		avg_sc := sc_sum / 4
		tail_m := gw_iabs64(mag) / 50
		if tail_m > 9999 { tail_m = 9999 }
		rank := i64(avg_sc) * 10000 + tail_m
		if rank > best_rank {
			best_rank = rank
			best.f = mf
			gw_sort_maj_slice(best.f[:])
			best.valid = true
			best.score = avg_sc
		}
	}
	return best
}

// General Non-Majority Boolean / MUX_3 / DNF / Even / Skewed-LTF Crystallizer (202 B struct, 128 B table).
GW_SupportLut6 :: struct {
	idx:   [6]u8,
	k:     u8,
	// 1-byte align pad before bal
	bal:   [64]i16,
	tbl:   [64]u8,
	valid: bool,
}
#assert(size_of(GW_SupportLut6) == 202)

gw_lut6_key :: #force_inline proc "contextless" (l: ^GW_SupportLut6, x: u32) -> int {
	a := 0
	for i in 0..<int(l.k) {
		a |= int((x >> uint(l.idx[i])) & 1) << uint(i)
	}
	return a
}

gw_lut6_init_support :: proc "contextless" (l: ^GW_SupportLut6, vars: []u8, nv: int) {
	l^ = {}
	n := nv if nv < 6 else 6
	l.k = u8(n)
	for i in 0..<n { l.idx[i] = vars[i] }
	for i in 1..<n {
		key := l.idx[i]
		j := i - 1
		for j >= 0 && l.idx[j] > key { l.idx[j + 1] = l.idx[j]; j -= 1 }
		l.idx[j + 1] = key
	}
	l.valid = true
}

gw_lut6_observe :: proc "contextless" (l: ^GW_SupportLut6, x: u32, y_pm1: int) {
	if !l.valid { return }
	a := gw_lut6_key(l, x)
	nv := i32(l.bal[a]) + i32(y_pm1)
	if nv > 32767 { nv = 32767 }
	if nv < -32767 { nv = -32767 }
	l.bal[a] = i16(nv)
	l.tbl[a] = 1 if l.bal[a] >= 0 else 0
}

gw_lut6_eval_pm1 :: #force_inline proc "contextless" (l: ^GW_SupportLut6, x: u32) -> int {
	if !l.valid { return 1 }
	return 1 if l.tbl[gw_lut6_key(l, x)] != 0 else -1
}

gw_lut6_eq :: proc "contextless" (a, b: ^GW_SupportLut6) -> bool {
	if a.k != b.k { return false }
	for i in 0..<int(a.k) {
		if a.idx[i] != b.idx[i] { return false }
	}
	rows := 1 << uint(a.k)
	for r in 0..<rows {
		if a.tbl[r] != b.tbl[r] { return false }
	}
	return true
}

gw_lut6_propose_support :: proc "contextless" (bt: ^GW_BoolTensor12, nv: int, out_vars: ^[6]u8) {
	sc: [GW_D]i64
	id: [GW_D]int
	for i in 0..<GW_D {
		id[i] = i
		c1 := gw_iabs64(i64(bt.m1[i]))
		top1: i64 = 0
		top2: i64 = 0
		for j in 0..<GW_D {
			if j == i { continue }
			v := gw_iabs64(gw_bt12_get_c2_off(bt, i, j))
			if v > top1 { top2 = top1; top1 = v }
			else if v > top2 { top2 = v }
		}
		sc[i] = c1 + top1 + (top2 / 2)
	}
	for i in 1..<GW_D {
		ki := id[i]
		kv := sc[ki]
		j := i - 1
		for j >= 0 && (sc[id[j]] < kv || (sc[id[j]] == kv && id[j] > ki)) {
			id[j + 1] = id[j]
			j -= 1
		}
		id[j + 1] = ki
	}
	for i in 0..<nv { out_vars[i] = u8(id[i]) }
	for i in 1..<nv {
		key := out_vars[i]
		j := i - 1
		for j >= 0 && out_vars[j] > key { out_vars[j + 1] = out_vars[j]; j -= 1 }
		out_vars[j + 1] = key
	}
}

gw_lut6_prune_irrelevant :: proc "contextless" (l: ^GW_SupportLut6) {
	if !l.valid { return }
	for bi := int(l.k) - 1; bi >= 0; bi -= 1 {
		rows := 1 << uint(l.k)
		bitm := 1 << uint(bi)
		dep := false
		for r in 0..<rows {
			if (r & bitm) == 0 && l.tbl[r] != l.tbl[r | bitm] {
				dep = true
				break
			}
		}
		if !dep && l.k > 1 {
			ntbl: [64]u8
			nidx: [6]u8
			nc := 0
			for i in 0..<int(l.k) {
				if i != bi { nidx[nc] = l.idx[i]; nc += 1 }
			}
			for r in 0..<rows {
				if (r & bitm) != 0 { continue }
				nr := 0
				sh: uint = 0
				for i in 0..<int(l.k) {
					if i != bi {
						if ((r >> uint(i)) & 1) != 0 { nr |= 1 << sh }
						sh += 1
					}
				}
				ntbl[nr] = l.tbl[r]
			}
			l.k = u8(nc)
			for i in 0..<nc { l.idx[i] = nidx[i] }
			l.tbl = ntbl
		}
	}
}
