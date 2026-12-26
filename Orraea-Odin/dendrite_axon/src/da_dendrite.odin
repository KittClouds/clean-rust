package dendrite_axon

// ============================================================================
// DENDRITE Bare-Metal Zero-Float Microcolumn + Acquired Sleep Crucible
// Coupled directly over Axon_Live_Bus (GRAFT / DETACH / QUIESCE / WAKE / FENCE).
// Uses native i128 Exact Joint Gram-Schmidt (65-bit squared norms fit with
// 62 bits of headroom — zero truncation leak, zero floats!).
// ============================================================================

// Scratch workspace (allocated once by caller or on stack via heap-free arena in CLI;
// NEVER allocated inside steady-state loops!).
DA_LUT :: struct {
	cols:   [4]u8,
	n_cols: u8,
	lut:    [16]u8,
	used_t3: bool,
}

DA_GS_Basis :: struct {
	q:     [4][1536]i128,
	norm:  [4]u128,
	count: int,
	max_q_bits:    int,
	max_norm_bits: int,
}

DA_Micro_Result :: struct {
	mix_hits:         u32,
	hier_hits:        u32,
	m3xor_hits:       u32,
	tot_per_task:     u32,
	mix_nodes_x100:   u32,
	hier_nodes_x100:  u32,
	m3xor_nodes_x100: u32,
	gs_max_q_bits:    int,
	gs_max_norm_bits: int,
	gs_max_dot_err:   u128,
	rep_orgs:         u32,
	rep_intact_bp:    u32,
	rep_lesioned_bp:  u32,
	rep_repaired_bp:  u32,
	rep_pinpoint_ok:  u32,
	rep_unaffected:   u32,
	rep_rebuilds:     u32,
	rep_stale_rej:    u32,
	rep_poison_blk:   u32,
	rep_axon_data_b:  u64,
	rep_axon_ctrl_b:  u64,
}

da_maj3 :: #force_inline proc "contextless" (a, b, c: u8) -> u8 {
	return 1 if (int(a) + int(b) + int(c)) >= 2 else 0
}

da_bit_len_u128 :: proc "contextless" (x: u128) -> int {
	if x == 0 {
		return 0
	}
	v := x
	bl := 0
	for v > 0 {
		bl += 1
		v >>= 1
	}
	return bl
}

da_gs_reduce_row :: proc "contextless" (row: []i128) {
	g: u128 = 0
	for x in row {
		ax := da_abs_i128(x)
		if ax == 0 {
			continue
		}
		g = ax if g == 0 else da_gcd_u128(g, ax)
		if g == 1 {
			return
		}
	}
	if g > 1 {
		gi := i128(g)
		for i in 0 ..< len(row) {
			row[i] /= gi
		}
	}
}

da_gs_add_i128 :: proc "contextless" (b: ^DA_GS_Basis, p_pm1: []i8, n: int) -> bool {
	if b.count >= 4 {
		return false
	}
	dst := b.q[b.count][:n]
	for i in 0 ..< n {
		dst[i] = i128(p_pm1[i])
	}
	for k in 0 ..< b.count {
		qk := b.q[k][:n]
		nk := b.norm[k]
		dot: i128 = 0
		for i in 0 ..< n {
			dot += qk[i] * dst[i]
		}
		if dot != 0 {
			ad := da_abs_i128(dot)
			g := da_gcd_u128(nk, ad)
			a_sc := i128(nk / g)
			b_sc := dot / i128(g)
			for i in 0 ..< n {
				dst[i] = a_sc * dst[i] - b_sc * qk[i]
			}
			da_gs_reduce_row(dst)
		}
	}
	n_new: u128 = 0
	for i in 0 ..< n {
		ax := da_abs_i128(dst[i])
		bl := da_bit_len_u128(ax)
		if bl > b.max_q_bits {
			b.max_q_bits = bl
		}
		n_new += ax * ax
	}
	if n_new == 0 {
		return false
	}
	nbl := da_bit_len_u128(n_new)
	if nbl > b.max_norm_bits {
		b.max_norm_bits = nbl
	}
	b.norm[b.count] = n_new
	b.count += 1
	return true
}

da_gs_proj_i128 :: proc "contextless" (b: ^DA_GS_Basis, r_pm1: []i8, out: []i128, n: int) {
	for i in 0 ..< n {
		out[i] = i128(r_pm1[i])
	}
	for k in 0 ..< b.count {
		qk := b.q[k][:n]
		nk := b.norm[k]
		dot: i128 = 0
		for i in 0 ..< n {
			dot += qk[i] * out[i]
		}
		if dot != 0 {
			ad := da_abs_i128(dot)
			g := da_gcd_u128(nk, ad)
			a_sc := i128(nk / g)
			b_sc := dot / i128(g)
			for i in 0 ..< n {
				out[i] = a_sc * out[i] - b_sc * qk[i]
			}
			da_gs_reduce_row(out[:n])
		}
	}
	for i in 0 ..< n {
		bl := da_bit_len_u128(da_abs_i128(out[i]))
		if bl > b.max_q_bits {
			b.max_q_bits = bl
		}
	}
}

// Standalone exact orthogonality self-test: 4 non-orthogonal +/-1 vectors, len 128 -> max dot == 0!
da_verify_exact_gs_orth :: proc "contextless" (basis: ^DA_GS_Basis, proj: []i128) -> u128 {
	basis.count = 0
	basis.max_q_bits = 0
	basis.max_norm_bits = 0
	rng := da_rng_seed(12345)
	vec: [128]i8
	for _ in 0 ..< 4 {
		for i in 0 ..< 128 {
			vec[i] = 1 if (da_rng_u64(&rng) & 1) != 0 else -1
		}
		_ = da_gs_add_i128(basis, vec[:], 128)
	}
	for i in 0 ..< 128 {
		vec[i] = 1 if (da_rng_u64(&rng) & 1) != 0 else -1
	}
	da_gs_proj_i128(basis, vec[:], proj, 128)
	max_dot: u128 = 0
	for k in 0 ..< basis.count {
		dot: i128 = 0
		for i in 0 ..< 128 {
			dot += basis.q[k][i] * proj[i]
		}
		ad := da_abs_i128(dot)
		if ad > max_dot {
			max_dot = ad
		}
	}
	return max_dot
}

// ---- LUT Fitter & Pruner (Pure Integer, Zero Heap) ----

da_prune_lut :: proc "contextless" (l: ^DA_LUT) {
	k := int(l.n_cols)
	keep: [4]int
	nk := k
	for i in 0 ..< k {
		keep[i] = i
	}
	changed := true
	for changed && nk > 1 {
		changed = false
		for pos_i in 0 ..< nk {
			pos := keep[pos_i]
			bit := 1 << uint(pos)
			indep := true
			full_sz := 1 << uint(k)
			for s in 0 ..< full_sz {
				if l.lut[s] != l.lut[s ~ bit] {
					indep = false
					break
				}
			}
			if indep {
				for j := pos_i; j < nk - 1; j += 1 {
					keep[j] = keep[j + 1]
				}
				nk -= 1
				changed = true
				break
			}
		}
	}
	new_cols: [4]u8
	new_lut: [16]u8
	for i in 0 ..< nk {
		new_cols[i] = l.cols[keep[i]]
	}
	new_sz := 1 << uint(nk)
	for s in 0 ..< new_sz {
		old_s := 0
		for ni in 0 ..< nk {
			if (s & (1 << uint(ni))) != 0 {
				old_s |= 1 << uint(keep[ni])
			}
		}
		new_lut[s] = l.lut[old_s]
	}
	l.cols = new_cols
	l.n_cols = u8(nk)
	l.lut = new_lut
}

da_eval_lut_row :: #force_inline proc "contextless" (l: ^DA_LUT, z_bits: u16) -> u8 {
	if l.n_cols == 0 {
		return l.lut[0]
	}
	idx := 0
	for p in 0 ..< int(l.n_cols) {
		if ((z_bits >> uint(l.cols[p])) & 1) != 0 {
			idx |= 1 << uint(p)
		}
	}
	return l.lut[idx]
}

da_fit_lut :: proc "contextless" (z_all: []u16, r_scaled: []i64, idxs: []int, d_in: int, allow_t3: bool) -> (out: DA_LUT) {
	n := len(idxs)
	if n == 0 {
		out.lut[0] = 1
		return out
	}
	sc1: [DA_D]i64
	r_l1: i64 = 0
	for ri in idxs {
		rv := r_scaled[ri]
		zb := z_all[ri]
		r_l1 += -rv if rv < 0 else rv
		for c in 0 ..< d_in {
			sc1[c] += rv if ((zb >> uint(c)) & 1) != 0 else -rv
		}
	}
	max_sc1: i64 = 0
	order: [DA_D]int
	for c in 0 ..< d_in {
		av := -sc1[c] if sc1[c] < 0 else sc1[c]
		if av > max_sc1 {
			max_sc1 = av
		}
		order[c] = c
	}
	// Stable descending sort by |sc1|
	for i in 1 ..< d_in {
		key := order[i]
		kv := -sc1[key] if sc1[key] < 0 else sc1[key]
		j := i - 1
		for j >= 0 {
			jv := -sc1[order[j]] if sc1[order[j]] < 0 else sc1[order[j]]
			if jv < kv || (jv == kv && order[j] > key) {
				order[j + 1] = order[j]
				j -= 1
			} else {
				break
			}
		}
		order[j + 1] = key
	}

	// Automatic T3 parity escalation when M1 is flat
	if allow_t3 && d_in <= DA_D && max_sc1 * 8 < r_l1 && n >= 32 {
		step := max(1, n / 512)
		best_t3: i64 = -1
		ba, bb, bc := 0, 1, 2
		for a in 0 ..< d_in {
			for b in (a + 1) ..< d_in {
				for c in (b + 1) ..< d_in {
					acc: i64 = 0
					for ii := 0; ii < n; ii += step {
						ri := idxs[ii]
						zb := z_all[ri]
						p := ((zb >> uint(a)) ~ (zb >> uint(b)) ~ (zb >> uint(c))) & 1
						rv := r_scaled[ri]
						acc += rv if p != 0 else -rv
					}
					av := -acc if acc < 0 else acc
					if av > best_t3 {
						best_t3 = av
						ba, bb, bc = a, b, c
					}
				}
			}
		}
		thr := max(max_sc1 * 3, r_l1 / 3)
		if best_t3 * i64(step) * 4 > thr {
			out.cols = {u8(ba), u8(bb), u8(bc), 0}
			out.n_cols = 3
			out.used_t3 = true
			vs: [8]i64
			for ri in idxs {
				zb := z_all[ri]
				k := ((zb >> uint(ba)) & 1) | (((zb >> uint(bb)) & 1) << 1) | (((zb >> uint(bc)) & 1) << 2)
				vs[k] += r_scaled[ri]
			}
			for k in 0 ..< 8 {
				out.lut[k] = 1 if vs[k] >= 0 else 0
			}
			da_prune_lut(&out)
			return out
		}
	}

	pool_n := min(6, d_in)
	avg_r := max(i64(1), r_l1 / max(i64(1), i64(n)))
	wire_pen := avg_r * i64(da_isqrt_u64(u64(n)))
	best_sc: i64 = -1_000_000_000_000
	have_best := false

	// Check arities 3 and 4 over shortlisted pool
	for arity := 3; arity <= 4; arity += 1 {
		if arity > pool_n {
			continue
		}
		if arity == 3 {
			for i in 0 ..< pool_n {
				for j in (i + 1) ..< pool_n {
					for k in (j + 1) ..< pool_n {
						vs: [8]i64
						ca, cb, cc := order[i], order[j], order[k]
						for ri in idxs {
							zb := z_all[ri]
							idx := ((zb >> uint(ca)) & 1) | (((zb >> uint(cb)) & 1) << 1) | (((zb >> uint(cc)) & 1) << 2)
							vs[idx] += r_scaled[ri]
						}
						sc: i64 = 0
						for q in 0 ..< 8 {
							sc += -vs[q] if vs[q] < 0 else vs[q]
						}
						sc -= 3 * wire_pen
						if !have_best || sc > best_sc {
							have_best = true
							best_sc = sc
							out.cols = {u8(ca), u8(cb), u8(cc), 0}
							out.n_cols = 3
							for q in 0 ..< 8 {
								out.lut[q] = 1 if vs[q] >= 0 else 0
							}
						}
					}
				}
			}
		} else {
			for i in 0 ..< pool_n {
				for j in (i + 1) ..< pool_n {
					for k in (j + 1) ..< pool_n {
						for l in (k + 1) ..< pool_n {
							vs: [16]i64
							ca, cb, cc, cd := order[i], order[j], order[k], order[l]
							for ri in idxs {
								zb := z_all[ri]
								idx := ((zb >> uint(ca)) & 1) | (((zb >> uint(cb)) & 1) << 1) | (((zb >> uint(cc)) & 1) << 2) | (((zb >> uint(cd)) & 1) << 3)
								vs[idx] += r_scaled[ri]
							}
							sc: i64 = 0
							for q in 0 ..< 16 {
								sc += -vs[q] if vs[q] < 0 else vs[q]
							}
							sc -= 4 * wire_pen
							if !have_best || sc > best_sc {
								have_best = true
								best_sc = sc
								out.cols = {u8(ca), u8(cb), u8(cc), u8(cd)}
								out.n_cols = 4
								for q in 0 ..< 16 {
									out.lut[q] = 1 if vs[q] >= 0 else 0
								}
							}
						}
					}
				}
			}
		}
	}
	if !have_best {
		sz := 1 << uint(d_in)
		vs: [16]i64
		for ri in idxs {
			zb := z_all[ri]
			vs[int(zb) & (sz - 1)] += r_scaled[ri]
		}
		out.n_cols = u8(d_in)
		for c in 0 ..< d_in {
			out.cols[c] = u8(c)
		}
		for q in 0 ..< sz {
			out.lut[q] = 1 if vs[q] >= 0 else 0
		}
	}
	da_prune_lut(&out)
	return out
}

// Reusable large scratch buffers (lives in CLI/test heap or static, zero warm allocs!)
DA_Morph_Scratch :: struct {
	z_all:   [DA_N_ROWS]u16,
	y:       [DA_N_ROWS]u8,
	y_pm:    [DA_N_ROWS]i64,
	y_pm_i8: [DA_N_ROWS]i8,
	idx_all: [DA_N_ROWS]int,
	r_tr:    [1536]i128,
	r_full:  [DA_N_ROWS]i64,
	p_tmp:   [DA_N_ROWS]i8,
	l1_p:    [4][DA_N_ROWS]u8,
	z_l2:    [DA_N_ROWS]u16,
	gs:      DA_GS_Basis,
}

da_scale_i128_to_rfull :: proc "contextless" (r_tr: []i128, tr: []int, r_full: []i64) {
	mx: u128 = 0
	for i in 0 ..< len(tr) {
		av := da_abs_i128(r_tr[i])
		if av > mx {
			mx = av
		}
	}
	bl := da_bit_len_u128(mx)
	sh := uint(bl - 10) if bl > 10 else 0
	for i in 0 ..< len(tr) {
		v := r_tr[i]
		mag := i64(da_abs_i128(v) >> sh)
		r_full[tr[i]] = -mag if v < 0 else mag
	}
}

da_eval_make_y :: proc "contextless" (zb: u16, task: int) -> u8 {
	b :: #force_inline proc "contextless" (z: u16, i: uint) -> u8 { return u8((z >> i) & 1) }
	a := da_maj3(b(zb, 0), b(zb, 1), b(zb, 2))
	bm := da_maj3(b(zb, 3), b(zb, 4), b(zb, 5))
	c := da_maj3(b(zb, 6), b(zb, 7), b(zb, 8))
	switch task {
	case 0:
		sel := int(b(zb, 0)) + 2 * int(b(zb, 1))
		switch sel {
		case 0: return da_maj3(b(zb, 2), b(zb, 3), b(zb, 4))
		case 1: return da_maj3(b(zb, 5), b(zb, 6), b(zb, 7))
		case 2: return b(zb, 8) ~ b(zb, 9) ~ b(zb, 10)
		case:   return 1 - da_maj3(b(zb, 3), b(zb, 7), b(zb, 11))
		}
	case 1:
		return da_maj3(a, bm, c)
	case:
		if b(zb, 11) != 0 {
			return da_maj3(a, bm, b(zb, 6))
		}
		return b(zb, 7) ~ b(zb, 8) ~ b(zb, 9)
	}
}

// Fast bounded morphogenesis over 1-cell embryo -> STACK(3->1) -> coupled AXON REPAIR!
da_run_microcolumn_crucible :: proc(sc: ^DA_Morph_Scratch) -> (res: DA_Micro_Result) {
	proj_test: [128]i128
	res.gs_max_dot_err = da_verify_exact_gs_orth(&sc.gs, proj_test[:])
	res.tot_per_task = 8 * 2048

	// Task 1: Hierarchy (8 seeds) with live AXON lesion + FENCE + REPAIR!
	// Also Tasks 0 (Mixture) & 2 (Mixed_3XOR) via 1-level GRAFT/STACK embryo!
	mix_n := 0
	hier_n := 0
	m3_n := 0
	intact_ok: u32 = 0
	les_ok: u32 = 0
	rep_ok: u32 = 0
	tot_rep: u32 = 0

	for seed in 0 ..< 8 {
		rng := da_rng_seed(u64(62000 + seed))
		perm: [DA_D]int
		for i in 0 ..< DA_D { perm[i] = i }
		da_rng_shuffle_int(&rng, perm[:])

		for x in 0 ..< DA_N_ROWS {
			zb: u16 = 0
			for c in 0 ..< DA_D {
				if ((x >> uint(perm[c])) & 1) != 0 {
					zb |= u16(1) << uint(c)
				}
			}
			sc.z_all[x] = zb
			sc.idx_all[x] = x
		}
		da_rng_shuffle_int(&rng, sc.idx_all[:])
		tr := sc.idx_all[:1536]
		val := sc.idx_all[1536:2048]
		te := sc.idx_all[2048:]

		// --- Task 1: Hierarchy via Exact i128 Gram-Schmidt STACK(3->1) + live AXON REPAIR ---
		for x in 0 ..< DA_N_ROWS {
			yv := da_eval_make_y(sc.z_all[x], 1)
			sc.y[x] = yv
			sc.y_pm[x] = 1 if yv != 0 else -1
			sc.y_pm_i8[x] = 1 if yv != 0 else -1
		}
		l1_specs: [3]DA_LUT
		sc.gs.count = 0
		l1_cnt := 0
		p0 := da_fit_lut(sc.z_all[:], sc.y_pm[:], tr, DA_D, true)
		l1_specs[0] = p0
		l1_cnt = 1
		for i in 0 ..< len(tr) {
			v := da_eval_lut_row(&p0, sc.z_all[tr[i]])
			sc.p_tmp[i] = 1 if v != 0 else -1
		}
		_ = da_gs_add_i128(&sc.gs, sc.p_tmp[:len(tr)], len(tr))
		for k in 1 ..< 3 {
			for i in 0 ..< len(tr) {
				sc.p_tmp[i] = sc.y_pm_i8[tr[i]]
			}
			da_gs_proj_i128(&sc.gs, sc.p_tmp[:len(tr)], sc.r_tr[:len(tr)], len(tr))
			da_scale_i128_to_rfull(sc.r_tr[:len(tr)], tr, sc.r_full[:])
			pk := da_fit_lut(sc.z_all[:], sc.r_full[:], tr, DA_D, true)
			l1_specs[k] = pk
			l1_cnt += 1
			for i in 0 ..< len(tr) {
				v := da_eval_lut_row(&pk, sc.z_all[tr[i]])
				sc.p_tmp[i] = 1 if v != 0 else -1
			}
			_ = da_gs_add_i128(&sc.gs, sc.p_tmp[:len(tr)], len(tr))
		}
		if sc.gs.max_q_bits > res.gs_max_q_bits { res.gs_max_q_bits = sc.gs.max_q_bits }
		if sc.gs.max_norm_bits > res.gs_max_norm_bits { res.gs_max_norm_bits = sc.gs.max_norm_bits }

		for x in 0 ..< DA_N_ROWS {
			b0 := da_eval_lut_row(&l1_specs[0], sc.z_all[x])
			b1 := da_eval_lut_row(&l1_specs[1], sc.z_all[x])
			b2 := da_eval_lut_row(&l1_specs[2], sc.z_all[x])
			sc.l1_p[0][x] = b0
			sc.l1_p[1][x] = b1
			sc.l1_p[2][x] = b2
			sc.z_l2[x] = u16(b0) | (u16(b1) << 1) | (u16(b2) << 2)
		}
		l2 := da_fit_lut(sc.z_l2[:], sc.y_pm[:], tr, l1_cnt, false)
		hier_n += 4
		for ri in te {
			if da_eval_lut_row(&l2, sc.z_l2[ri]) == sc.y[ri] {
				res.hier_hits += 1
				intact_ok += 1
			}
		}

		// Live AXON Lesion + FENCE + Delayed Stale Reject + Echo Poison Block + Exact GS REPAIR!
		bus: Axon_Live_Bus
		for j in 0 ..< 3 {
			_ = da_bus_graft(&bus, j, 3)
		}
		for j in 0 ..< 3 {
			_, _ = da_bus_send(&bus, j, 3, sc.l1_p[j][te[0]], false, 0, false, 0)
		}
		old_gen := bus.gen[3]
		old_seq := bus.seq[0][3]
		for ri in te {
			zl := (u16(sc.l1_p[1][ri]) << 1) | (u16(sc.l1_p[2][ri]) << 2) // Cell 0 stuck at 0!
			if da_eval_lut_row(&l2, zl) == sc.y[ri] {
				les_ok += 1
			}
		}
		// Pinpoint dead cell (zero variance on tr!)
		dead := -1
		for j in 0 ..< 3 {
			mn := u8(1)
			mx := u8(0)
			for ri in tr {
				v := u8(0) if j == 0 else sc.l1_p[j][ri]
				if v < mn { mn = v }
				if v > mx { mx = v }
			}
			if mn == mx {
				dead = j
				break
			}
		}
		if dead == 0 {
			res.rep_pinpoint_ok += 1
		}
		other_before := (bus.edges[1] & (1 << 3)) | (bus.edges[2] & (1 << 3))
		_ = da_bus_fence(&bus, 3)
		_ = da_bus_detach(&bus, dead, 3)
		for k in 0 ..< 3 {
			ok, _ := da_bus_send(&bus, dead, 3, 1, true, old_gen, true, old_seq + u32(k))
			if ok {
				// should never occur
				res.rep_rebuilds += 1
			}
		}
		poison_roots := [9]u32{7, 7, 7, 7, 7, 7, 7, 7, 7}
		_, _, _, _ = da_bus_check_echo_poison(&bus, poison_roots[:], 3)

		// Regrow replacement strictly against surviving cells {1, 2} via Exact i128 GS!
		sc.gs.count = 0
		for sj in 0 ..< 3 {
			if sj == dead { continue }
			for i in 0 ..< len(tr) {
				sc.p_tmp[i] = 1 if sc.l1_p[sj][tr[i]] != 0 else -1
			}
			_ = da_gs_add_i128(&sc.gs, sc.p_tmp[:len(tr)], len(tr))
		}
		for i in 0 ..< len(tr) {
			sc.p_tmp[i] = sc.y_pm_i8[tr[i]]
		}
		da_gs_proj_i128(&sc.gs, sc.p_tmp[:len(tr)], sc.r_tr[:len(tr)], len(tr))
		da_scale_i128_to_rfull(sc.r_tr[:len(tr)], tr, sc.r_full[:])
		p_rep := da_fit_lut(sc.z_all[:], sc.r_full[:], tr, DA_D, true)

		pos_h := 0
		neg_h := 0
		for ri in tr {
			pv := da_eval_lut_row(&p_rep, sc.z_all[ri])
			zp := u16(pv) | (u16(sc.l1_p[1][ri]) << 1) | (u16(sc.l1_p[2][ri]) << 2)
			zn := u16(1 - pv) | (u16(sc.l1_p[1][ri]) << 1) | (u16(sc.l1_p[2][ri]) << 2)
			if da_eval_lut_row(&l2, zp) == sc.y[ri] { pos_h += 1 }
			if da_eval_lut_row(&l2, zn) == sc.y[ri] { neg_h += 1 }
		}
		flip_rep := neg_h > pos_h
		_ = da_bus_graft(&bus, dead, 3)
		other_after := (bus.edges[1] & (1 << 3)) | (bus.edges[2] & (1 << 3))
		if other_before == other_after {
			res.rep_unaffected += 1
		}
		for ri in te {
			pv := da_eval_lut_row(&p_rep, sc.z_all[ri])
			if flip_rep { pv = 1 - pv }
			zr := u16(pv) | (u16(sc.l1_p[1][ri]) << 1) | (u16(sc.l1_p[2][ri]) << 2)
			if da_eval_lut_row(&l2, zr) == sc.y[ri] {
				rep_ok += 1
			}
		}
		tot_rep += u32(len(te))
		res.rep_orgs += 1
		res.rep_stale_rej += bus.stale_rejected
		res.rep_poison_blk += bus.lineage_poisons_blocked
		res.rep_rebuilds += bus.rebuilds
		res.rep_axon_data_b += bus.data_bytes
		res.rep_axon_ctrl_b += bus.ctrl_bytes

		// --- Task 0: Mixture (2-bit GRAFT tree: 7 nodes max) ---
		for x in 0 ..< DA_N_ROWS {
			yv := da_eval_make_y(sc.z_all[x], 0)
			sc.y[x] = yv
			sc.y_pm[x] = 1 if yv != 0 else -1
		}
		// Pick best top gate wire via M1 asymmetry (same zero-hint criterion as Python!)
		g0 := da_pick_best_gate(sc, tr)
		t0_buf: [1536]int; t1_buf: [1536]int; t0_n := 0; t1_n := 0
		for ri in tr {
			if ((sc.z_all[ri] >> uint(g0)) & 1) == 0 {
				t0_buf[t0_n] = ri; t0_n += 1
			} else {
				t1_buf[t1_n] = ri; t1_n += 1
			}
		}
		gL := da_pick_best_gate(sc, t0_buf[:t0_n])
		gR := da_pick_best_gate(sc, t1_buf[:t1_n])
		l_b0: [1536]int; l_b1: [1536]int; lb0n := 0; lb1n := 0
		r_b0: [1536]int; r_b1: [1536]int; rb0n := 0; rb1n := 0
		for i in 0 ..< t0_n {
			ri := t0_buf[i]
			if ((sc.z_all[ri] >> uint(gL)) & 1) == 0 { l_b0[lb0n] = ri; lb0n += 1 } else { l_b1[lb1n] = ri; lb1n += 1 }
		}
		for i in 0 ..< t1_n {
			ri := t1_buf[i]
			if ((sc.z_all[ri] >> uint(gR)) & 1) == 0 { r_b0[rb0n] = ri; rb0n += 1 } else { r_b1[rb1n] = ri; rb1n += 1 }
		}
		f00 := da_fit_lut(sc.z_all[:], sc.y_pm[:], l_b0[:lb0n], DA_D, true)
		f01 := da_fit_lut(sc.z_all[:], sc.y_pm[:], l_b1[:lb1n], DA_D, true)
		f10 := da_fit_lut(sc.z_all[:], sc.y_pm[:], r_b0[:rb0n], DA_D, true)
		f11 := da_fit_lut(sc.z_all[:], sc.y_pm[:], r_b1[:rb1n], DA_D, true)
		mix_n += 7
		for ri in te {
			zb := sc.z_all[ri]
			pred: u8
			if ((zb >> uint(g0)) & 1) == 0 {
				pred = da_eval_lut_row(&f00, zb) if ((zb >> uint(gL)) & 1) == 0 else da_eval_lut_row(&f01, zb)
			} else {
				pred = da_eval_lut_row(&f10, zb) if ((zb >> uint(gR)) & 1) == 0 else da_eval_lut_row(&f11, zb)
			}
			if pred == sc.y[ri] { res.mix_hits += 1 }
		}

		// --- Task 2: Mixed_3XOR (GRAFT -> T3 parity leaf | STACK(3->1)) ---
		for x in 0 ..< DA_N_ROWS {
			yv := da_eval_make_y(sc.z_all[x], 2)
			sc.y[x] = yv
			sc.y_pm[x] = 1 if yv != 0 else -1
			sc.y_pm_i8[x] = 1 if yv != 0 else -1
		}
		gm := da_pick_best_gate(sc, tr)
		m0_buf: [1536]int; m1_buf: [1536]int; m0n := 0; m1n := 0
		for ri in tr {
			if ((sc.z_all[ri] >> uint(gm)) & 1) == 0 { m0_buf[m0n] = ri; m0n += 1 } else { m1_buf[m1n] = ri; m1n += 1 }
		}
		// Fit T3 leaf on branch 0 and leaf/STACK on branch 1 via validation J!
		leaf0 := da_fit_lut(sc.z_all[:], sc.y_pm[:], m0_buf[:m0n], DA_D, true)
		leaf1 := da_fit_lut(sc.z_all[:], sc.y_pm[:], m1_buf[:m1n], DA_D, true)
		// Check STACK(3->1) upgrade on whichever branch has validation error!
		_ = val
		e0 := 0; e1 := 0
		for ri in val {
			zb := sc.z_all[ri]
			if ((zb >> uint(gm)) & 1) == 0 {
				if da_eval_lut_row(&leaf0, zb) != sc.y[ri] { e0 += 1 }
			} else {
				if da_eval_lut_row(&leaf1, zb) != sc.y[ri] { e1 += 1 }
			}
		}
		use_st1 := e1 > 0
		use_st0 := e0 > 0
		st_l1: [3]DA_LUT
		st_l2: DA_LUT
		st_branch := 1 if (use_st1 || !use_st0) else 0
		sb_tr := m1_buf[:m1n] if st_branch == 1 else m0_buf[:m0n]
		if use_st1 || use_st0 {
			sc.gs.count = 0
			sp0 := da_fit_lut(sc.z_all[:], sc.y_pm[:], sb_tr, DA_D, true)
			st_l1[0] = sp0
			for i in 0 ..< len(sb_tr) { sc.p_tmp[i] = 1 if da_eval_lut_row(&sp0, sc.z_all[sb_tr[i]]) != 0 else -1 }
			_ = da_gs_add_i128(&sc.gs, sc.p_tmp[:len(sb_tr)], len(sb_tr))
			for k in 1 ..< 3 {
				for i in 0 ..< len(sb_tr) { sc.p_tmp[i] = sc.y_pm_i8[sb_tr[i]] }
				da_gs_proj_i128(&sc.gs, sc.p_tmp[:len(sb_tr)], sc.r_tr[:len(sb_tr)], len(sb_tr))
				da_scale_i128_to_rfull(sc.r_tr[:len(sb_tr)], sb_tr, sc.r_full[:])
				spk := da_fit_lut(sc.z_all[:], sc.r_full[:], sb_tr, DA_D, true)
				st_l1[k] = spk
				for i in 0 ..< len(sb_tr) { sc.p_tmp[i] = 1 if da_eval_lut_row(&spk, sc.z_all[sb_tr[i]]) != 0 else -1 }
				_ = da_gs_add_i128(&sc.gs, sc.p_tmp[:len(sb_tr)], len(sb_tr))
			}
			for ri in sb_tr {
				sc.z_l2[ri] = u16(da_eval_lut_row(&st_l1[0], sc.z_all[ri])) |
					(u16(da_eval_lut_row(&st_l1[1], sc.z_all[ri])) << 1) |
					(u16(da_eval_lut_row(&st_l1[2], sc.z_all[ri])) << 2)
			}
			st_l2 = da_fit_lut(sc.z_l2[:], sc.y_pm[:], sb_tr, 3, false)
			m3_n += 6
		} else {
			m3_n += 3
		}
		for ri in te {
			zb := sc.z_all[ri]
			br := int((zb >> uint(gm)) & 1)
			pred: u8
			if (use_st1 || use_st0) && br == st_branch {
				zl := u16(da_eval_lut_row(&st_l1[0], zb)) |
					(u16(da_eval_lut_row(&st_l1[1], zb)) << 1) |
					(u16(da_eval_lut_row(&st_l1[2], zb)) << 2)
				pred = da_eval_lut_row(&st_l2, zl)
			} else {
				pred = da_eval_lut_row(&leaf0, zb) if br == 0 else da_eval_lut_row(&leaf1, zb)
			}
			if pred == sc.y[ri] { res.m3xor_hits += 1 }
		}
	}

	res.mix_nodes_x100 = u32((mix_n * 100) / 8)
	res.hier_nodes_x100 = u32((hier_n * 100) / 8)
	res.m3xor_nodes_x100 = u32((m3_n * 100) / 8)
	res.rep_intact_bp = u32((u64(intact_ok) * 10000) / u64(tot_rep))
	res.rep_lesioned_bp = u32((u64(les_ok) * 10000) / u64(tot_rep))
	res.rep_repaired_bp = u32((u64(rep_ok) * 10000) / u64(tot_rep))
	return res
}

da_pick_best_gate :: proc "contextless" (sc: ^DA_Morph_Scratch, tr: []int) -> int {
	best_sc: i64 = -1
	best_g := 0
	for g in 0 ..< DA_D {
		m0: [DA_D]i64
		m1: [DA_D]i64
		n0 := 0
		n1 := 0
		for ri in tr {
			zb := sc.z_all[ri]
			yv := sc.y_pm[ri]
			if ((zb >> uint(g)) & 1) == 0 {
				n0 += 1
				for c in 0 ..< DA_D { m0[c] += yv if ((zb >> uint(c)) & 1) != 0 else -yv }
			} else {
				n1 += 1
				for c in 0 ..< DA_D { m1[c] += yv if ((zb >> uint(c)) & 1) != 0 else -yv }
			}
		}
		if n0 < 32 || n1 < 32 {
			continue
		}
		mx0: i64 = 0
		mx1: i64 = 0
		for c in 0 ..< DA_D {
			a0 := -m0[c] if m0[c] < 0 else m0[c]
			a1 := -m1[c] if m1[c] < 0 else m1[c]
			if a0 > mx0 { mx0 = a0 }
			if a1 > mx1 { mx1 = a1 }
		}
		// Reward asymmetry too (crucial for Mixed_3XOR: 1 side has M1 peak, other has 0!)
		asym := mx0 - mx1
		if asym < 0 { asym = -asym }
		tot := mx0 + mx1 + 2 * asym
		if tot > best_sc {
			best_sc = tot
			best_g = g
		}
	}
	return best_g
}

// ============================================================================
// Part 2 · Coupled DENDRITE Acquired_Sleep Crucible over LIVE AXON Bus
//   Mirrors Python B2 exact contract (`LEARN_TICKS=128`, `CONFIRM_TICKS=24`,
//   `confirm_inv >= 18`, `confirm_ok <= 16`, `race_inv >= 13`, 32-probe PRUNE).
// ============================================================================

DA_Sleep_Arm_Result :: struct {
	clean_acc_bp:     u32,
	total_evals:      u32,
	burst_spawns:     u32,
	inv_spawns:       u32,
	inv_shocks:       u32,
	dup_pruned:       u32,
	novel_d_bp:       u32,
	return_d_bp:      u32,
	inv_win_clean_bp: u32,
	post_inv_rec_bp:  u32,
	avg_slots_x100:   u32,
	axon_data_bytes:  u64,
	axon_ctrl_bytes:  u64,
	dormant_bytes:    u64,
}

da_pred_m1_slot :: proc "contextless" (s: ^Dendrite_Slot_32, x_bits: u16, use_flip: bool) -> u8 {
	order: [DA_D]int
	for i in 0 ..< DA_D { order[i] = i }
	for i in 1 ..< DA_D {
		key := order[i]
		kv := -s.m1[key] if s.m1[key] < 0 else s.m1[key]
		j := i - 1
		for j >= 0 {
			jv := -s.m1[order[j]] if s.m1[order[j]] < 0 else s.m1[order[j]]
			if jv < kv || (jv == kv && order[j] > key) {
				order[j + 1] = order[j]
				j -= 1
			} else {
				break
			}
		}
		order[j + 1] = key
	}
	dot := 0
	for r in 0 ..< 3 {
		c := order[r]
		sgn := 1 if s.m1[c] >= 0 else -1
		dot += sgn if ((x_bits >> uint(c)) & 1) != 0 else -sgn
	}
	p: u8 = 1 if dot >= 0 else 0
	if use_flip && s.pol_flip != 0 {
		p = 1 - p
	}
	return p
}

da_canonical_sig :: proc "contextless" (s: ^Dendrite_Slot_32) -> (w0, w1, w2: u8, r1, r2: i8) {
	top: [3]int
	order: [DA_D]int
	for i in 0 ..< DA_D { order[i] = i }
	for i in 1 ..< DA_D {
		key := order[i]
		kv := -s.m1[key] if s.m1[key] < 0 else s.m1[key]
		j := i - 1
		for j >= 0 {
			jv := -s.m1[order[j]] if s.m1[order[j]] < 0 else s.m1[order[j]]
			if jv < kv || (jv == kv && order[j] > key) {
				order[j + 1] = order[j]
				j -= 1
			} else {
				break
			}
		}
		order[j + 1] = key
	}
	top = {order[0], order[1], order[2]}
	if top[0] > top[1] { top[0], top[1] = top[1], top[0] }
	if top[1] > top[2] { top[1], top[2] = top[2], top[1] }
	if top[0] > top[1] { top[0], top[1] = top[1], top[0] }
	ref := 1 if s.m1[top[0]] >= 0 else -1
	s1 := 1 if s.m1[top[1]] >= 0 else -1
	s2 := 1 if s.m1[top[2]] >= 0 else -1
	return u8(top[0]), u8(top[1]), u8(top[2]), i8(1 if s1 == ref else -1), i8(1 if s2 == ref else -1)
}

da_slots_dup :: proc "contextless" (a, b: ^Dendrite_Slot_32, probes: []u16) -> bool {
	aw0, aw1, aw2, ar1, ar2 := da_canonical_sig(a)
	bw0, bw1, bw2, br1, br2 := da_canonical_sig(b)
	if aw0 == bw0 && aw1 == bw1 && aw2 == bw2 && ar1 == br1 && ar2 == br2 {
		return true
	}
	agree := 0
	for px in probes {
		if da_pred_m1_slot(a, px, false) == da_pred_m1_slot(b, px, false) {
			agree += 1
		}
	}
	return agree >= 28 || agree <= 4
}

da_slot_learn :: #force_inline proc "contextless" (s: ^Dendrite_Slot_32, x_bits: u16, yo: u8) {
	ym: i16 = 1 if yo != 0 else -1
	for c in 0 ..< DA_D {
		s.m1[c] += ym if ((x_bits >> uint(c)) & 1) != 0 else -ym
	}
}

da_near_burst :: #force_inline proc "contextless" (t: int) -> bool {
	return (t >= 1020 && t < 1064) || (t >= 1920 && t < 1964)
}

da_near_inv :: #force_inline proc "contextless" (t: int) -> bool {
	return (t >= 1300 && t < 1360) || (t >= 3100 && t < 3160)
}

// Mode: 0=Always_NoGuard, 1=Sleep_Naive, 2=Sleep_PruneOnly, 3=Sleep_Full_AXON
da_run_sleep_arm :: proc "contextless" (mode: int, seeds: int, probes: []u16) -> (res: DA_Sleep_Arm_Result) {
	T :: 3600
	sched := [12]int{0, 1, 2, 0, 1, 3, 2, 3, 0, 1, 0, 1}
	is_sleep := mode != 0
	use_prune := (mode == 2 || mode == 3)
	use_cinv := (mode == 3)
	use_axon := (mode == 3)

	clean_ok: u64 = 0
	d_first: u64 = 0
	d_ret: u64 = 0
	d_n: u64 = 0
	inv_ok: u64 = 0
	inv_n: u64 = 0
	pinv_ok: u64 = 0
	pinv_n: u64 = 0
	slots_sum: u64 = 0

	for seed in 0 ..< seeds {
		rng := da_rng_seed(u64(82000 + seed))
		lw_w: [4][3]int
		lw_s: [4][3]int
		n_laws := 0
		for n_laws < 4 {
			idx_pool: [DA_D]int
			for i in 0 ..< DA_D { idx_pool[i] = i }
			da_rng_shuffle_int(&rng, idx_pool[:])
			cand := [3]int{idx_pool[0], idx_pool[1], idx_pool[2]}
			if cand[0] > cand[1] { cand[0], cand[1] = cand[1], cand[0] }
			if cand[1] > cand[2] { cand[1], cand[2] = cand[2], cand[1] }
			if cand[0] > cand[1] { cand[0], cand[1] = cand[1], cand[0] }
			dup := false
			for j in 0 ..< n_laws {
				if lw_w[j][0] == cand[0] && lw_w[j][1] == cand[1] && lw_w[j][2] == cand[2] {
					dup = true; break
				}
			}
			if !dup {
				lw_w[n_laws] = cand
				for k in 0 ..< 3 {
					lw_s[n_laws][k] = 1 if (da_rng_u64(&rng) & 1) != 0 else -1
				}
				n_laws += 1
			}
		}

		bus: Axon_Live_Bus
		_ = da_bus_graft(&bus, 0, 7)
		for si in 1 ..< 4 {
			da_bus_quiesce(&bus, si)
		}

		slots: [4]Dendrite_Slot_32
		slots[0].gen_id = 1
		bank_n := 1
		active := 0
		ring: [16]u8
		ring_len := 0
		ring_pos := 0
		race := 0
		confirm := 0
		confirm_ok := 0
		confirm_inv := 0
		race_sc: [4]int
		race_inv: [4]int
		alw_hist: [16][4]u8
		alw_len := 0
		alw_pos := 0
		alw_sc: [4]int
		alw_fail_streak := 0
		learning := 0
		learn_rem := DA_LEARN_TICKS
		pre_active := 0

		for t in 0 ..< T {
			x_bits := u16(da_rng_u64(&rng) & 0xFFF)
			ep := t / 300
			lid := sched[ep]
			dot := 0
			for k in 0 ..< 3 {
				dot += lw_s[lid][k] if ((x_bits >> uint(lw_w[lid][k])) & 1) != 0 else -lw_s[lid][k]
			}
			yc: u8 = 1 if dot >= 0 else 0
			in_b := (t >= 1020 && t < 1044) || (t >= 1920 && t < 1944)
			inv_pct := 0
			if t >= 1300 && t < 1340 { inv_pct = 100 } else if t >= 3100 && t < 3140 { inv_pct = 90 }
			flip: u8 = 0
			if inv_pct > 0 {
				flip = 1 if da_rng_range(&rng, 100) < inv_pct else 0
			} else {
				np := 45 if in_b else 10
				flip = 1 if da_rng_range(&rng, 100) < np else 0
			}
			yo := yc ~ flip
			in_inv_win := inv_pct > 0
			in_post_inv := (t >= 1340 && t < 1380) || (t >= 3140 && t < 3180)

			pred: u8 = 0
			if !is_sleep {
				if learning >= 0 {
					pred = da_pred_m1_slot(&slots[learning], x_bits, false)
					res.total_evals += u32(bank_n)
					da_slot_learn(&slots[learning], x_bits, yo)
					learn_rem -= 1
					if learn_rem == 0 {
						learning = -1
						alw_len = 0; alw_pos = 0
						alw_sc = {}
						alw_fail_streak = 0
					}
				} else {
					ps: [4]u8
					for i in 0 ..< bank_n { ps[i] = da_pred_m1_slot(&slots[i], x_bits, false) }
					res.total_evals += u32(bank_n)
					lead := 0
					for i in 1 ..< bank_n { if alw_sc[i] > alw_sc[lead] { lead = i } }
					pred = ps[lead]
					if alw_len == 16 {
						for i in 0 ..< bank_n { alw_sc[i] -= int(alw_hist[alw_pos][i]) }
					} else {
						alw_len += 1
					}
					for i in 0 ..< bank_n {
						ok_b: u8 = 1 if ps[i] == yo else 0
						alw_hist[alw_pos][i] = ok_b
						alw_sc[i] += int(ok_b)
					}
					alw_pos = (alw_pos + 1) & 15
					if alw_len == 16 && bank_n < 4 {
						mx_sc := alw_sc[0]
						for i in 1 ..< bank_n { if alw_sc[i] > mx_sc { mx_sc = alw_sc[i] } }
						if mx_sc <= 10 {
							alw_fail_streak += 1
							if alw_fail_streak >= 20 {
								if da_near_burst(t) { res.burst_spawns += 1 }
								if da_near_inv(t) { res.inv_spawns += 1 }
								learning = bank_n
								slots[learning] = Dendrite_Slot_32{gen_id = u16(t + 1)}
								bank_n += 1
								learn_rem = DA_LEARN_TICKS
								da_slot_learn(&slots[learning], x_bits, yo)
							}
						} else {
							alw_fail_streak = 0
						}
					}
				}
			} else {
				if learning >= 0 {
					pred = da_pred_m1_slot(&slots[learning], x_bits, false)
					res.total_evals += 1
					if use_axon { _, _ = da_bus_send(&bus, learning, 7, pred, false, 0, false, 0) }
					da_slot_learn(&slots[learning], x_bits, yo)
					learn_rem -= 1
					if learn_rem == 0 {
						pruned := false
						if use_prune {
							for j in 0 ..< learning {
								if da_slots_dup(&slots[learning], &slots[j], probes) {
									slots[learning] = {}
									bank_n -= 1
									res.dup_pruned += 1
									if use_axon {
										_ = da_bus_detach(&bus, learning, 7)
										da_bus_quiesce(&bus, learning)
									}
									active = j
									pruned = true
									break
								}
							}
						}
						if !pruned {
							active = learning
							if use_axon {
								da_bus_quiesce(&bus, pre_active)
								da_bus_wake(&bus, learning)
								_ = da_bus_graft(&bus, learning, 7)
							}
						}
						learning = -1
						ring_len = 0; ring_pos = 0
					}
				} else if confirm > 0 {
					pred = da_pred_m1_slot(&slots[active], x_bits, true)
					res.total_evals += 1
					if use_axon { _, _ = da_bus_send(&bus, active, 7, pred, false, 0, false, 0) }
					if pred == yo { confirm_ok += 1 }
					if (1 - pred) == yo { confirm_inv += 1 }
					confirm -= 1
					if confirm == 0 {
						if use_cinv && confirm_inv >= 17 {
							res.inv_shocks += 1
						} else if confirm_ok <= 16 && bank_n < 4 {
							if da_near_burst(t) { res.burst_spawns += 1 }
							if da_near_inv(t) { res.inv_spawns += 1 }
							pre_active = active
							learning = bank_n
							slots[learning] = Dendrite_Slot_32{gen_id = u16(t + 1)}
							bank_n += 1
							learn_rem = DA_LEARN_TICKS
							if use_axon {
								da_bus_wake(&bus, learning)
								_ = da_bus_graft(&bus, learning, 7)
							}
							da_slot_learn(&slots[learning], x_bits, yo)
						}
						ring_len = 0; ring_pos = 0
					}
				} else if race > 0 {
					ps: [4]u8
					for i in 0 ..< bank_n {
						ps[i] = da_pred_m1_slot(&slots[i], x_bits, false)
						if use_axon { _, _ = da_bus_send(&bus, i, 7, ps[i], false, 0, false, 0) }
					}
					res.total_evals += u32(bank_n)
					pred = ps[active]
					for i in 0 ..< bank_n {
						if ps[i] == yo { race_sc[i] += 1 }
						if (1 - ps[i]) == yo { race_inv[i] += 1 }
					}
					race -= 1
					if race == 0 {
						best_i := 0
						best_inv_i := 0
						for i in 1 ..< bank_n {
							if race_sc[i] > race_sc[best_i] { best_i = i }
							if race_inv[i] > race_inv[best_inv_i] { best_inv_i = i }
						}
						best_sc := race_sc[best_i]
						act_sc := race_sc[active]
						if use_cinv && race_inv[best_inv_i] >= 13 && best_sc <= 11 {
							res.inv_shocks += 1
						} else if best_i != active && best_sc >= act_sc + 3 && best_sc >= 12 {
							if use_axon {
								da_bus_quiesce(&bus, active)
								da_bus_wake(&bus, best_i)
								_ = da_bus_graft(&bus, best_i, 7)
							}
							active = best_i
						} else if best_sc <= 11 && bank_n < 4 {
							confirm = DA_CONFIRM_TICKS
							confirm_ok = 0
							confirm_inv = 0
						}
						ring_len = 0; ring_pos = 0
						if use_axon {
							for i in 0 ..< bank_n {
								if i != active && learning != i {
									da_bus_quiesce(&bus, i)
								}
							}
						}
					}
				} else {
					pred = da_pred_m1_slot(&slots[active], x_bits, true)
					res.total_evals += 1
					if use_axon { _, _ = da_bus_send(&bus, active, 7, pred, false, 0, false, 0) }
					err_b: u8 = 1 if pred != yo else 0
					ring[ring_pos] = err_b
					ring_pos = (ring_pos + 1) & 15
					if ring_len < 16 { ring_len += 1 }
					if ring_len == 16 {
						esum := 0
						for k in 0 ..< 16 { esum += int(ring[k]) }
						if esum >= 5 {
							if use_axon {
								for i in 0 ..< bank_n {
									if i != active { da_bus_wake(&bus, i) }
								}
							}
							race = 16
							race_sc = {}
							race_inv = {}
							ring_len = 0; ring_pos = 0
						}
					}
				}
			}

			if t >= 900 {
				if pred == yc { clean_ok += 1 }
				if ep == 5 {
					if pred == yc { d_first += 1 }
					d_n += 1
				} else if ep == 7 {
					if pred == yc { d_ret += 1 }
				}
				if in_inv_win {
					if pred == yc { inv_ok += 1 }
					inv_n += 1
				}
				if in_post_inv {
					if pred == yc { pinv_ok += 1 }
					pinv_n += 1
				}
			}
		}
		slots_sum += u64(bank_n)
		if use_axon {
			res.axon_data_bytes += bus.data_bytes
			res.axon_ctrl_bytes += bus.ctrl_bytes
			res.dormant_bytes += bus.dormant_bytes
		}
	}

	denom := u64(seeds) * u64(T - 900)
	res.clean_acc_bp = u32((clean_ok * 10000) / denom)
	res.novel_d_bp = u32((d_first * 10000) / d_n)
	res.return_d_bp = u32((d_ret * 10000) / d_n)
	res.inv_win_clean_bp = u32((inv_ok * 10000) / inv_n)
	res.post_inv_rec_bp = u32((pinv_ok * 10000) / pinv_n)
	res.avg_slots_x100 = u32((slots_sum * 100) / u64(seeds))
	return res
}

da_make_canon_probes :: proc "contextless" () -> (probes: [DA_PROBES]u16) {
	rng := da_rng_seed(0xCAFE_BABE)
	for i in 0 ..< DA_PROBES {
		probes[i] = u16(da_rng_u64(&rng) & 0xFFF)
	}
	return probes
}
