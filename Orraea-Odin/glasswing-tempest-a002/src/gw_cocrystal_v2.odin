package glasswing_tempest_a002

// Self-contained pure integer Odin port of Glasswing v2 CoCrystalV2 & V2BankShelter
// (from experiments/glasswing-v2-self-boundary-v01/glasswing_v2.hpp).
// Zero floats, zero heap allocation, zero `do` statements.

GW_V2_MAX_POOL :: 96
GW_V2_K_L1     :: 4
GW_V2_MAX_N    :: 1024

GW_V2_HMask :: struct {
	lo: u64,
	hi: u64,
}

gw_v2_hm_get :: #force_inline proc "contextless" (m: ^GW_V2_HMask, i: int) -> bool {
	if i < 64 {
		return ((m.lo >> uint(i)) & 1) != 0
	}
	return ((m.hi >> uint(i - 64)) & 1) != 0
}

gw_v2_hm_set :: #force_inline proc "contextless" (m: ^GW_V2_HMask, i: int) {
	if i < 64 {
		m.lo |= u64(1) << uint(i)
	} else {
		m.hi |= u64(1) << uint(i - 64)
	}
}

gw_v2_hm_clear :: #force_inline proc "contextless" (m: ^GW_V2_HMask) {
	m.lo = 0
	m.hi = 0
}

GW_PlaneV2 :: struct {
	w: [GW_D]i16,
}

gw_pv2_score :: #force_inline proc "contextless" (p: ^GW_PlaneV2, x: ^[GW_D]i8) -> int {
	z := 0
	for j in 0..<GW_D {
		z += int(p.w[j]) * int(x[j])
	}
	return z
}

gw_pv2_predict :: #force_inline proc "contextless" (p: ^GW_PlaneV2, x: ^[GW_D]i8) -> int {
	return 1 if gw_pv2_score(p, x) >= 0 else 0
}

gw_pv2_learn :: proc "contextless" (p: ^GW_PlaneV2, x: ^[GW_D]i8, y: int) {
	sgn := 2 * y - 1
	for j in 0..<GW_D {
		v := int(p.w[j]) + sgn * int(x[j])
		if v > 32767 {
			v = 32767
		} else if v < -32767 {
			v = -32767
		}
		p.w[j] = i16(v)
	}
}

gw_v2_topk_sign_plane :: proc "contextless" (vec: ^[GW_D]i32, k: int = 5) -> GW_PlaneV2 {
	p: GW_PlaneV2
	used: [GW_D]bool
	for _ in 0..<k {
		best := -1
		bv: i32 = 0
		for j in 0..<GW_D {
			if used[j] { continue }
			av := gw_iabs32(vec[j])
			if av > bv {
				bv = av
				best = j
			}
		}
		if best < 0 || bv == 0 { break }
		used[best] = true
		p.w[best] = 1 if vec[best] > 0 else -1
	}
	return p
}

gw_v2_fit_2lut_bin :: proc "contextless" (ha, hb, y: []u8, n: int, tab: ^[4]u8) -> int {
	c0, c1: [4]int
	for t in 0..<n {
		code := int(ha[t]) | (int(hb[t]) << 1)
		if y[t] != 0 { c1[code] += 1 } else { c0[code] += 1 }
	}
	err := 0
	for a in 0..<4 {
		tab[a] = 1 if c1[a] > c0[a] else 0
		err += c1[a] if c1[a] < c0[a] else c0[a]
	}
	return err
}

GW_Xor2Unit :: struct {
	wa, wb: GW_PlaneV2,
	tab:    [4]u8,
}

gw_x2_predict :: #force_inline proc "contextless" (u: ^GW_Xor2Unit, x: ^[GW_D]i8) -> int {
	return int(u.tab[gw_pv2_predict(&u.wa, x) | (gw_pv2_predict(&u.wb, x) << 1)])
}

GW_Xor2_Scratch :: struct {
	ha: [GW_V2_MAX_N]u8,
	hb: [GW_V2_MAX_N]u8,
	yc: [GW_V2_MAX_N]u8,
}

gw_x2_fit :: proc "contextless" (
	X:          [][GW_D]i8,
	y:          []u8,
	n:          int,
	scratch:    ^GW_Xor2_Scratch,
	n_pivots:   int = 4,
	ref_epochs: int = 5,
) -> GW_Xor2Unit {
	C: [GW_D][GW_D]i32
	for t in 0..<n {
		s := i32(2 * int(y[t]) - 1)
		for u in 0..<GW_D {
			su := s * i32(X[t][u])
			for v in (u + 1)..<GW_D {
				add := su * i32(X[t][v])
				C[u][v] += add
				C[v][u] += add
			}
		}
	}
	row_l1: [GW_D]i32
	for u in 0..<GW_D {
		for v in 0..<GW_D {
			row_l1[u] += gw_iabs32(C[u][v])
		}
	}
	best_u: GW_Xor2Unit
	best_err := n + 1
	chosen_u: [GW_D]bool
	ha := scratch.ha[:n]
	hb := scratch.hb[:n]
	for _ in 0..<n_pivots {
		u_star := -1
		bu: i32 = -1
		for u in 0..<GW_D {
			if !chosen_u[u] && row_l1[u] > bu {
				bu = row_l1[u]
				u_star = u
			}
		}
		if u_star < 0 { break }
		chosen_u[u_star] = true
		v_list := [2]int{0, 1}
		if gw_iabs32(C[u_star][1]) > gw_iabs32(C[u_star][0]) {
			v_list[0] = 1
			v_list[1] = 0
		}
		for v in 2..<GW_D {
			av := gw_iabs32(C[u_star][v])
			if av > gw_iabs32(C[u_star][v_list[0]]) {
				v_list[1] = v_list[0]
				v_list[0] = v
			} else if av > gw_iabs32(C[u_star][v_list[1]]) {
				v_list[1] = v
			}
		}
		for vi in 0..<2 {
			v_star := v_list[vi]
			col: [GW_D]i32
			for r in 0..<GW_D {
				col[r] = C[r][v_star]
			}
			ks := [2]int{5, 7}
			for ki in 0..<2 {
				kk := ks[ki]
				cur: GW_Xor2Unit
				cur.wa = gw_v2_topk_sign_plane(&C[u_star], kk)
				cur.wb = gw_v2_topk_sign_plane(&col, kk)
				for _ in 0..<ref_epochs {
					for t in 0..<n {
						ha[t] = u8(gw_pv2_predict(&cur.wa, &X[t]))
						hb[t] = u8(gw_pv2_predict(&cur.wb, &X[t]))
					}
					gw_v2_fit_2lut_bin(ha, hb, y, n, &cur.tab)
					for t in 0..<n {
						sa := gw_pv2_score(&cur.wa, &X[t])
						sb := gw_pv2_score(&cur.wb, &X[t])
						a := 1 if sa >= 0 else 0
						b := 1 if sb >= 0 else 0
						yt := int(y[t])
						if int(cur.tab[a | (b << 1)]) == yt { continue }
						one: u32 = 0
						zero: u32 = 0
						for q in u32(0)..<4 {
							if int(cur.tab[q]) == yt {
								one |= q
								zero |= 3 ~ q
							}
						}
						fm := one ~ zero
						if (fm & 1) != 0 { gw_pv2_learn(&cur.wa, &X[t], int(one & 1)) }
						if (fm & 2) != 0 { gw_pv2_learn(&cur.wb, &X[t], int((one >> 1) & 1)) }
						if fm == 0 {
							if gw_iabs32(i32(sa)) <= gw_iabs32(i32(sb)) {
								gw_pv2_learn(&cur.wa, &X[t], 1 - a)
							} else {
								gw_pv2_learn(&cur.wb, &X[t], 1 - b)
							}
						}
					}
				}
				for t in 0..<n {
					ha[t] = u8(gw_pv2_predict(&cur.wa, &X[t]))
					hb[t] = u8(gw_pv2_predict(&cur.wb, &X[t]))
				}
				err := gw_v2_fit_2lut_bin(ha, hb, y, n, &cur.tab)
				if err < best_err {
					best_err = err
					best_u = cur
				}
			}
		}
	}
	pl: GW_PlaneV2
	for _ in 0..<4 {
		for t in 0..<n {
			if gw_pv2_predict(&pl, &X[t]) != int(y[t]) {
				gw_pv2_learn(&pl, &X[t], int(y[t]))
			}
		}
	}
	err_p := 0
	for t in 0..<n {
		if gw_pv2_predict(&pl, &X[t]) != int(y[t]) { err_p += 1 }
	}
	if err_p < best_err {
		best_u = {}
		best_u.wa = pl
		best_u.tab = [4]u8{0, 1, 0, 1}
	}
	return best_u
}

GW_LearnedCircuit :: struct {
	wire:  [GW_L][3]u8,
	tab:   [GW_L][8]u8,
	valid: [GW_L][8]u8,
	ready: bool,
}

gw_lc_predict :: proc "contextless" (c: ^GW_LearnedCircuit, hm: ^GW_V2_HMask) -> u32 {
	y: u32 = 0
	for j in 0..<GW_L {
		idx := (1 if gw_v2_hm_get(hm, int(c.wire[j][0])) else 0) |
		       (2 if gw_v2_hm_get(hm, int(c.wire[j][1])) else 0) |
		       (4 if gw_v2_hm_get(hm, int(c.wire[j][2])) else 0)
		y |= u32(c.tab[j][idx]) << uint(2 * j)
	}
	return y
}

gw_lc_infer_preimage_up :: proc "contextless" (
	c:       ^GW_LearnedCircuit,
	y:       u32,
	m_units: int,
	km:      ^GW_V2_HMask,
	kv:      ^GW_V2_HMask,
) -> bool {
	gw_v2_hm_clear(km)
	gw_v2_hm_clear(kv)
	changed := true
	for changed {
		changed = false
		for j in 0..<GW_L {
			u := int(c.wire[j][0])
			v := int(c.wire[j][1])
			w := int(c.wire[j][2])
			if u >= m_units || v >= m_units || w >= m_units { continue }
			yj := int((y >> uint(2 * j)) & 3)
			one := 0
			zero := 0
			for a in 0..<8 {
				if c.valid[j][a] == 0 {
					one = 7
					zero = 7
					break
				}
				if int(c.tab[j][a]) != yj { continue }
				bu := (a & 1) != 0
				bv := ((a >> 1) & 1) != 0
				bw := ((a >> 2) & 1) != 0
				if (gw_v2_hm_get(km, u) && gw_v2_hm_get(kv, u) != bu) ||
				   (gw_v2_hm_get(km, v) && gw_v2_hm_get(kv, v) != bv) ||
				   (gw_v2_hm_get(km, w) && gw_v2_hm_get(kv, w) != bw) {
					continue
				}
				one |= a
				zero |= (7 ~ a)
			}
			if (one | zero) == 0 { return false }
			fm := one ~ zero
			nodes := [3]int{u, v, w}
			for q in 0..<3 {
				if ((fm >> uint(q)) & 1) != 0 && !gw_v2_hm_get(km, nodes[q]) {
					gw_v2_hm_set(km, nodes[q])
					if ((one >> uint(q)) & 1) != 0 {
						gw_v2_hm_set(kv, nodes[q])
					}
					changed = true
				}
			}
		}
	}
	return true
}

gw_lc_fit_wires_and_tabs :: proc "contextless" (
	c:       ^GW_LearnedCircuit,
	H:       []GW_V2_HMask,
	Y:       []u32,
	n:       int,
	m_units: int,
) {
	for j in 0..<GW_L {
		ch := [3]int{0, 1 % m_units, 2 % m_units}
		last_err := n + 1
		for slot in 0..<3 {
			best_err := n + 1
			best_pi := 0
			for pi in 0..<m_units {
				dup := false
				for q in 0..<slot {
					if ch[q] == pi { dup = true }
				}
				if dup { continue }
				cnt: [8][4]int
				for t in 0..<n {
					code := 0
					for q in 0..<slot {
						if gw_v2_hm_get(&H[t], ch[q]) { code |= 1 << uint(q) }
					}
					if gw_v2_hm_get(&H[t], pi) { code |= 1 << uint(slot) }
					cnt[code][(Y[t] >> uint(2 * j)) & 3] += 1
				}
				kst := 1 << uint(slot + 1)
				err := 0
				for a in 0..<kst {
					tot := 0
					mx := 0
					for col in 0..<4 {
						tot += cnt[a][col]
						if cnt[a][col] > mx { mx = cnt[a][col] }
					}
					err += tot - mx
				}
				if err < best_err {
					best_err = err
					best_pi = pi
				}
			}
			ch[slot] = best_pi
			last_err = best_err
		}
		if last_err * 100 > n * 1 && m_units >= 3 {
			mcap := m_units if m_units < 40 else 40
			bp_err := n + 1
			bp_a := ch[0]
			bp_b := ch[1]
			for a in 0..<mcap {
				for b in (a + 1)..<mcap {
					cnt: [4][4]int
					for t in 0..<n {
						code := (1 if gw_v2_hm_get(&H[t], a) else 0) | (2 if gw_v2_hm_get(&H[t], b) else 0)
						cnt[code][(Y[t] >> uint(2 * j)) & 3] += 1
					}
					err := 0
					for s in 0..<4 {
						tot := 0
						mx := 0
						for col in 0..<4 {
							tot += cnt[s][col]
							if cnt[s][col] > mx { mx = cnt[s][col] }
						}
						err += tot - mx
					}
					if err < bp_err {
						bp_err = err
						bp_a = a
						bp_b = b
					}
				}
			}
			bp_c := 0
			b3_err := n + 1
			for pi in 0..<m_units {
				if pi == bp_a || pi == bp_b { continue }
				cnt: [8][4]int
				for t in 0..<n {
					code := (1 if gw_v2_hm_get(&H[t], bp_a) else 0) |
					        (2 if gw_v2_hm_get(&H[t], bp_b) else 0) |
					        (4 if gw_v2_hm_get(&H[t], pi) else 0)
					cnt[code][(Y[t] >> uint(2 * j)) & 3] += 1
				}
				err := 0
				for s in 0..<8 {
					tot := 0
					mx := 0
					for col in 0..<4 {
						tot += cnt[s][col]
						if cnt[s][col] > mx { mx = cnt[s][col] }
					}
					err += tot - mx
				}
				if err < b3_err {
					b3_err = err
					bp_c = pi
				}
			}
			if b3_err < last_err {
				ch[0] = bp_a
				ch[1] = bp_b
				ch[2] = bp_c
			}
		}
		for q in 0..<3 { c.wire[j][q] = u8(ch[q]) }
		cnt: [8][4]int
		for t in 0..<n {
			code := (1 if gw_v2_hm_get(&H[t], ch[0]) else 0) |
			        (2 if gw_v2_hm_get(&H[t], ch[1]) else 0) |
			        (4 if gw_v2_hm_get(&H[t], ch[2]) else 0)
			cnt[code][(Y[t] >> uint(2 * j)) & 3] += 1
		}
		for a in 0..<8 {
			tot := 0
			best_c := 0
			best_v := 0
			for col in 0..<4 {
				tot += cnt[a][col]
				if cnt[a][col] > best_v {
					best_v = cnt[a][col]
					best_c = col
				}
			}
			c.tab[j][a] = u8(best_c)
			c.valid[j][a] = 1 if tot > 0 else 0
		}
	}
	c.ready = true
}

GW_CoCrystalV2 :: struct {
	pool:     [GW_V2_MAX_POOL]GW_PlaneV2,
	m_units:  int,
	m_active: int,
	circ:     GW_LearnedCircuit,
}

gw_cc2_eval_h :: proc "contextless" (cc: ^GW_CoCrystalV2, x: ^[GW_D]i8) -> GW_V2_HMask {
	hm: GW_V2_HMask
	for i in 0..<cc.m_units {
		if gw_pv2_predict(&cc.pool[i], x) != 0 {
			gw_v2_hm_set(&hm, i)
		}
	}
	return hm
}

gw_cc2_push_dedup :: proc "contextless" (
	cc:      ^GW_CoCrystalV2,
	p_in:    GW_PlaneV2,
	X:       [][GW_D]i8,
	n:       int,
	H_buf:   []GW_V2_HMask,
	min_var: int = 4,
) {
	if cc.m_units >= GW_V2_MAX_POOL { return }
	p := p_in
	n_ones := 0
	for t in 0..<n {
		if gw_pv2_predict(&p, &X[t]) != 0 { n_ones += 1 }
	}
	if n_ones < min_var || n_ones > n - min_var { return }
	for u in 0..<cc.m_units {
		agree := 0
		for t in 0..<n {
			if gw_v2_hm_get(&H_buf[t], u) == (gw_pv2_predict(&p, &X[t]) != 0) { agree += 1 }
		}
		if agree * 100 > n * 88 || agree * 100 < n * 12 { return }
	}
	id := cc.m_units
	cc.m_units += 1
	cc.pool[id] = p
	for t in 0..<n {
		if gw_pv2_predict(&p, &X[t]) != 0 { gw_v2_hm_set(&H_buf[t], id) }
	}
}

gw_cc2_prune_to_active :: proc "contextless" (cc: ^GW_CoCrystalV2) {
	remap: [GW_V2_MAX_POOL]int
	for i in 0..<GW_V2_MAX_POOL { remap[i] = -1 }
	n_new := 0
	for j in 0..<GW_L {
		for q in 0..<3 {
			old_i := int(cc.circ.wire[j][q])
			if remap[old_i] < 0 {
				remap[old_i] = n_new
				cc.pool[n_new] = cc.pool[old_i]
				n_new += 1
			}
			cc.circ.wire[j][q] = u8(remap[old_i])
		}
	}
	cc.m_units = n_new
	cc.m_active = n_new
}

gw_cc2_fit :: proc "contextless" (
	cc:           ^GW_CoCrystalV2,
	X:            [][GW_D]i8,
	Y:            []u32,
	n:            int,
	H_buf:        []GW_V2_HMask,
	x2_scratch:   ^GW_Xor2_Scratch,
	use_refine:   bool = true,
	do_prune:     bool = true,
	outer_rounds: int  = 6,
) {
	cc.m_units = 0
	cc.m_active = 0
	cc.circ = {}
	for t in 0..<n { gw_v2_hm_clear(&H_buf[t]) }

	for j in 0..<GW_L {
		for ch in 0..<3 {
			p: GW_PlaneV2
			for _ in 0..<3 {
				for t in 0..<n {
					b0 := int((Y[t] >> uint(2 * j)) & 1)
					b1 := int((Y[t] >> uint(2 * j + 1)) & 1)
					yt := b0 if ch == 0 else (b1 if ch == 1 else (b0 ~ b1))
					if gw_pv2_predict(&p, &X[t]) != yt { gw_pv2_learn(&p, &X[t], yt) }
				}
			}
			ok := 0
			for t in 0..<n {
				b0 := int((Y[t] >> uint(2 * j)) & 1)
				b1 := int((Y[t] >> uint(2 * j + 1)) & 1)
				yt := b0 if ch == 0 else (b1 if ch == 1 else (b0 ~ b1))
				if gw_pv2_predict(&p, &X[t]) == yt { ok += 1 }
			}
			if ok * 100 >= n * 62 { gw_cc2_push_dedup(cc, p, X, n, H_buf) }
			if ok * 100 < n * 88 {
				C: [GW_D][GW_D]i32
				for t in 0..<n {
					b0 := int((Y[t] >> uint(2 * j)) & 1)
					b1 := int((Y[t] >> uint(2 * j + 1)) & 1)
					yt := b0 if ch == 0 else (b1 if ch == 1 else (b0 ~ b1))
					s := i32(2 * yt - 1)
					for u in 0..<GW_D {
						su := s * i32(X[t][u])
						for v in (u + 1)..<GW_D {
							add := su * i32(X[t][v])
							C[u][v] += add
							C[v][u] += add
						}
					}
				}
				u_s := 0
				best_l1: i32 = -1
				for u in 0..<GW_D {
					l1: i32 = 0
					for v in 0..<GW_D { l1 += gw_iabs32(C[u][v]) }
					if l1 > best_l1 { best_l1 = l1; u_s = u }
				}
				v_s := 0
				for v in 1..<GW_D {
					if gw_iabs32(C[u_s][v]) > gw_iabs32(C[u_s][v_s]) { v_s = v }
				}
				col: [GW_D]i32
				for r in 0..<GW_D { col[r] = C[r][v_s] }
				gw_cc2_push_dedup(cc, gw_v2_topk_sign_plane(&C[u_s], 5), X, n, H_buf)
				gw_cc2_push_dedup(cc, gw_v2_topk_sign_plane(&col, 5), X, n, H_buf)
			}
		}
	}
	if cc.m_units < 3 { return }

	rounds := outer_rounds if use_refine else 0
	for rd in 0..<rounds {
		for t in 0..<n { H_buf[t] = gw_cc2_eval_h(cc, &X[t]) }
		gw_lc_fit_wires_and_tabs(&cc.circ, H_buf, Y, n, cc.m_units)
		for t in 0..<n {
			raw_s: [GW_V2_MAX_POOL]int
			ht: GW_V2_HMask
			for i in 0..<cc.m_units {
				raw_s[i] = gw_pv2_score(&cc.pool[i], &X[t])
				if raw_s[i] >= 0 { gw_v2_hm_set(&ht, i) }
			}
			vote: [GW_V2_MAX_POOL]i8
			for j in 0..<GW_L {
				u := int(cc.circ.wire[j][0])
				v := int(cc.circ.wire[j][1])
				w := int(cc.circ.wire[j][2])
				code := (1 if gw_v2_hm_get(&ht, u) else 0) |
				        (2 if gw_v2_hm_get(&ht, v) else 0) |
				        (4 if gw_v2_hm_get(&ht, w) else 0)
				yt := int((Y[t] >> uint(2 * j)) & 3)
				if int(cc.circ.tab[j][code]) == yt { continue }
				one: u32 = 0
				zero: u32 = 0
				for a in u32(0)..<8 {
					if cc.circ.valid[j][a] != 0 && int(cc.circ.tab[j][a]) == yt {
						one |= a
						zero |= 7 ~ a
					}
				}
				if (one | zero) == 0 { continue }
				fm := one ~ zero
				if fm != 0 {
					if (fm & 1) != 0 { vote[u] += i8(2 * int(one & 1) - 1) }
					if (fm & 2) != 0 { vote[v] += i8(2 * int((one >> 1) & 1) - 1) }
					if (fm & 4) != 0 { vote[w] += i8(2 * int((one >> 2) & 1) - 1) }
				} else {
					mu := gw_iabs32(i32(raw_s[u]))
					mv := gw_iabs32(i32(raw_s[v]))
					mw := gw_iabs32(i32(raw_s[w]))
					tgt := u if (mu <= mv && mu <= mw) else (v if mv <= mw else w)
					cur_b := 1 if gw_v2_hm_get(&ht, tgt) else 0
					vote[tgt] += i8(2 * (1 - cur_b) - 1)
				}
			}
			for i in 0..<cc.m_units {
				cur_b := 1 if gw_v2_hm_get(&ht, i) else 0
				if vote[i] > 0 && cur_b == 0 { gw_pv2_learn(&cc.pool[i], &X[t], 1) }
				else if vote[i] < 0 && cur_b == 1 { gw_pv2_learn(&cc.pool[i], &X[t], 0) }
			}
		}
		if rd == 2 {
			for t in 0..<n { H_buf[t] = gw_cc2_eval_h(cc, &X[t]) }
			gw_lc_fit_wires_and_tabs(&cc.circ, H_buf, Y, n, cc.m_units)
			used_slot: [GW_V2_MAX_POOL]bool
			for j in 0..<GW_L {
				for q in 0..<3 { used_slot[cc.circ.wire[j][q]] = true }
			}
			free_slots: [GW_V2_MAX_POOL]int
			nf := 0
			for i in 0..<cc.m_units {
				if !used_slot[i] { free_slots[nf] = i; nf += 1 }
			}
			for i in cc.m_units..<GW_V2_MAX_POOL {
				free_slots[nf] = i; nf += 1
			}
			fp := 0
			for j in 0..<GW_L {
				if fp + 1 >= nf { break }
				j_err := 0
				for t in 0..<n {
					u := int(cc.circ.wire[j][0])
					v := int(cc.circ.wire[j][1])
					w := int(cc.circ.wire[j][2])
					code := (1 if gw_v2_hm_get(&H_buf[t], u) else 0) |
					        (2 if gw_v2_hm_get(&H_buf[t], v) else 0) |
					        (4 if gw_v2_hm_get(&H_buf[t], w) else 0)
					if int(cc.circ.tab[j][code]) != int((Y[t] >> uint(2 * j)) & 3) { j_err += 1 }
				}
				if j_err * 100 > n * 2 {
					for ch in 0..<2 {
						if fp + 1 >= nf { break }
						for t in 0..<n {
							x2_scratch.yc[t] = u8((Y[t] >> uint(2 * j + ch)) & 1)
						}
						xu := gw_x2_fit(X, x2_scratch.yc[:n], n, x2_scratch, 4, 5)
						s0 := free_slots[fp]
						s1 := free_slots[fp + 1]
						fp += 2
						cc.pool[s0] = xu.wa
						cc.pool[s1] = xu.wb
						if s0 >= cc.m_units { cc.m_units = s0 + 1 }
						if s1 >= cc.m_units { cc.m_units = s1 + 1 }
					}
				}
			}
		}
	}
	for t in 0..<n { H_buf[t] = gw_cc2_eval_h(cc, &X[t]) }
	gw_lc_fit_wires_and_tabs(&cc.circ, H_buf, Y, n, cc.m_units)
	if do_prune { gw_cc2_prune_to_active(cc) } else { cc.m_active = cc.m_units }
}

GW_V2BankShelter :: struct {
	f:       [GW_V2_K_L1]GW_PlaneV2,
	err:     [GW_V2_K_L1]u16,
	streak:  [GW_V2_K_L1]u8,
	sealed:  [GW_V2_K_L1]bool,
	used:    int,
	chosen:  int,
	pending: [12]u32,
	head:    int,
}

gw_v2bs_init :: proc "contextless" (b: ^GW_V2BankShelter, p0: GW_PlaneV2) {
	b^ = {}
	b.f[0] = p0
	b.sealed[0] = true
	b.used = 1
	b.chosen = 0
}

gw_v2bs_predict :: #force_inline proc "contextless" (b: ^GW_V2BankShelter, x: ^[GW_D]i8) -> int {
	return gw_pv2_predict(&b.f[b.chosen], x)
}

gw_v2bs_repair :: proc "contextless" (b: ^GW_V2BankShelter, x: ^[GW_D]i8, y: int) {
	v: u32 = (u32(1) << 25) | (u32(y) << 24)
	for i in 0..<GW_D {
		if x[i] > 0 { v |= u32(1) << uint(i) }
	}
	old := b.pending[b.head]
	b.pending[b.head] = v
	b.head = (b.head + 1) % 12
	if old == 0 { return }
	prev: [GW_D]i8
	for i in 0..<GW_D {
		prev[i] = 1 if ((old >> uint(i)) & 1) != 0 else -1
	}
	old_y := int((old >> 24) & 1)
	if gw_pv2_predict(&b.f[b.chosen], &prev) != old_y {
		gw_pv2_learn(&b.f[b.chosen], &prev, old_y)
	}
}

gw_v2bs_discard_dormant :: proc "contextless" (b: ^GW_V2BankShelter) {
	b.f[0] = b.f[b.chosen]
	b.err[0] = b.err[b.chosen]
	b.streak[0] = b.streak[b.chosen]
	b.sealed[0] = b.sealed[b.chosen]
	for s in 1..<GW_V2_K_L1 {
		b.f[s] = {}
		b.err[s] = 0
		b.streak[s] = 0
		b.sealed[s] = false
	}
	b.used = 1
	b.chosen = 0
}

gw_v2bs_update :: proc "contextless" (b: ^GW_V2BankShelter, x: ^[GW_D]i8, y: int, fast: bool) {
	best := b.chosen
	for i in 0..<b.used {
		miss := u16(1) if gw_pv2_predict(&b.f[i], x) != y else u16(0)
		b.err[i] = ((b.err[i] << 1) | miss) & 4095
		if gw_pop32(u32(b.err[i])) < gw_pop32(u32(b.err[best])) { best = i }
	}
	old := b.chosen
	if b.sealed[b.chosen] {
		gap := 1 if fast else 2
		if gw_pop32(u32(b.err[best])) + gap <= gw_pop32(u32(b.err[b.chosen])) { b.chosen = best }
		if gw_pop32(u32(b.err[best])) >= 4 {
			if b.used < GW_V2_K_L1 {
				b.chosen = b.used
				b.used += 1
			} else {
				b.chosen = (b.chosen + 1) % GW_V2_K_L1
			}
			b.f[b.chosen] = {}
			b.err[b.chosen] = 0
			b.streak[b.chosen] = 0
			b.sealed[b.chosen] = false
		}
	}
	if old != b.chosen {
		for q in 0..<12 { b.pending[q] = 0 }
	}
	if b.sealed[b.chosen] {
		gw_v2bs_repair(b, x, y)
		return
	}
	if gw_pv2_predict(&b.f[b.chosen], x) != y {
		gw_pv2_learn(&b.f[b.chosen], x, y)
		b.streak[b.chosen] = 0
		return
	}
	b.streak[b.chosen] += 1
	if b.streak[b.chosen] >= 64 {
		b.sealed[b.chosen] = true
	}
}
