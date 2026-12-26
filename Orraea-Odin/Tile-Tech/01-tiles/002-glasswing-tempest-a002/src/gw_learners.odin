package glasswing_tempest_a002

// Glasswing v3 + v4 Streaming Learners (zero floats, zero heap allocation inside learners).
// Exact byte-for-byte structural parity with tempest_core.hpp and tempest_v4.hpp:
//   GW_MiniHist            = 8 B
//   GW_ShortlistPool       = 4,480 B (x2 = 8,960 B vs Lacey 178,344 B = 19.9x smaller)
//   GW_FallbackScratch     = 10,120 B (SoA: 2,024 * 4 + 2,024 * 1)
//   GW_ShortlistView       = 13,640 B
//   GW_ShortlistSimLearner = 81,040 B (vs Lacey 221,952 B = 2.74x smaller)
//   GW_TinyMoments         = 19,442 B (vs Lacey 36,000 B)
//   GW_TinyWing            = 40,220 B (vs Lacey 221,952 B = 5.52x smaller)

GW_Dict :: struct {
	f: [GW_S]GW_Maj,
	n: int,
}

gw_dict_eval :: proc "contextless" (d: ^GW_Dict, x: u32) -> u32 {
	u: u32 = 0
	for i in 0..<d.n {
		u |= u32(gw_maj_eval_bit(d.f[i], x)) << uint(i)
	}
	return u
}

gw_dict_has :: proc "contextless" (d: ^GW_Dict, m_in: GW_Maj) -> bool {
	m := m_in
	gw_maj_fix(&m)
	for i in 0..<d.n {
		if gw_maj_eq(d.f[i], m) { return true }
	}
	return false
}

GW_MiniHist :: struct {
	rows: u32,
	a:    u8,
	b:    u8,
	c:    u8,
	loss: u8,
}
#assert(size_of(GW_MiniHist) == 8)

gw_mh_key :: #force_inline proc "contextless" (mh: ^GW_MiniHist, u: u32) -> int {
	return int(((u >> uint(mh.a)) & 1) | (((u >> uint(mh.b)) & 1) << 1) | (((u >> uint(mh.c)) & 1) << 2))
}

gw_mh_get_sym :: #force_inline proc "contextless" (mh: ^GW_MiniHist, r: int) -> int {
	nib := (mh.rows >> uint(4 * r)) & 0xF
	return int(nib & 3) if (nib & 4) != 0 else -1
}

gw_mh_set_sym :: #force_inline proc "contextless" (mh: ^GW_MiniHist, r: int, sym: int) {
	sh := uint(4 * r)
	mh.rows = (mh.rows & ~(u32(0xF) << sh)) | (u32((sym & 3) | 4) << sh)
}

GW_FallbackScratch :: struct {
	rows: [GW_TRIPLES]u32,
	loss: [GW_TRIPLES]u8,
}
#assert(size_of(GW_FallbackScratch) == 10120)

gw_fb_get_sym :: #force_inline proc "contextless" (fb: ^GW_FallbackScratch, k, r: int) -> int {
	nib := (fb.rows[k] >> uint(4 * r)) & 0xF
	return int(nib & 3) if (nib & 4) != 0 else -1
}

gw_fb_set_sym :: #force_inline proc "contextless" (fb: ^GW_FallbackScratch, k, r, sym: int) {
	sh := uint(4 * r)
	fb.rows[k] = (fb.rows[k] & ~(u32(0xF) << sh)) | (u32((sym & 3) | 4) << sh)
}

GW_Triple :: struct {
	i, j, k: u8,
}

gw_triple_key :: #force_inline proc "contextless" (t: ^GW_Triple, u: u32) -> int {
	return int(((u >> uint(t.i)) & 1) | (((u >> uint(t.j)) & 1) << 1) | (((u >> uint(t.k)) & 1) << 2))
}

GW_Winner :: struct {
	q: GW_Triple,
	y: [8]u8,
}

GW_Pred :: struct {
	word:        u32,
	agreed:      u32,
	missing_hyp: u32,
}

GW_ShortlistPool :: struct {
	slot: [GW_L][GW_SHORT_T]GW_MiniHist,
}
#assert(size_of(GW_ShortlistPool) == 4480)

GW_BAL_FACT := [9]int{1, 1, 2, 6, 24, 120, 720, 5040, 40320}

gw_balanced_vote_mini :: proc "contextless" (mh: ^GW_MiniHist, row_key: int, mass: ^[4]int) -> bool {
	if mh.loss != 0 { return false }
	left := [4]int{2, 2, 2, 2}
	missing := 8
	for r in 0..<8 {
		s := gw_mh_get_sym(mh, r)
		if s >= 0 {
			left[s] -= 1
			missing -= 1
		}
	}
	pairs := 0
	for z in left {
		if z < 0 { return false }
		if z == 2 { pairs += 1 }
	}
	possible := GW_BAL_FACT[missing] >> uint(pairs)
	v := gw_mh_get_sym(mh, row_key)
	if v >= 0 {
		mass[v] += possible
	} else {
		for i in 0..<4 {
			mass[i] += (possible * left[i]) / missing
		}
	}
	return true
}

gw_balanced_vote_one :: proc "contextless" (fb: ^GW_FallbackScratch, k, row_key: int, mass: ^[4]int) -> bool {
	if fb.loss[k] != 0 { return false }
	left := [4]int{2, 2, 2, 2}
	missing := 8
	for r in 0..<8 {
		s := gw_fb_get_sym(fb, k, r)
		if s >= 0 {
			left[s] -= 1
			missing -= 1
		}
	}
	pairs := 0
	for z in left {
		if z < 0 { return false }
		if z == 2 { pairs += 1 }
	}
	possible := GW_BAL_FACT[missing] >> uint(pairs)
	v := gw_fb_get_sym(fb, k, row_key)
	if v >= 0 {
		mass[v] += possible
	} else {
		for i in 0..<4 {
			mass[i] += (possible * left[i]) / missing
		}
	}
	return true
}

GW_DictRelStats :: struct {
	m1: [GW_L][3][GW_S]i8,
	m2: [GW_L][3][GW_PAIRS]i8,
}

gw_rel_add :: proc "contextless" (rel: ^GW_DictRelStats, u: u32, n_dict: int, y: u32) {
	z: [GW_S]i8
	for i in 0..<n_dict {
		z[i] = 1 if ((u >> uint(i)) & 1) != 0 else -1
	}
	for j in 0..<GW_L {
		sy := int((y >> uint(2 * j)) & 3)
		a := 1 if (sy & 1) != 0 else -1
		b := 1 if (sy & 2) != 0 else -1
		c := a * b
		for i in 0..<n_dict {
			zi := int(z[i])
			rel.m1[j][0][i] = i8(int(rel.m1[j][0][i]) + zi * a)
			rel.m1[j][1][i] = i8(int(rel.m1[j][1][i]) + zi * b)
			rel.m1[j][2][i] = i8(int(rel.m1[j][2][i]) + zi * c)
		}
		p := 0
		for i in 0..<n_dict {
			za := int(z[i]) * a
			zb := int(z[i]) * b
			zc := int(z[i]) * c
			for k in (i + 1)..<GW_D {
				if k < n_dict {
					zk := int(z[k])
					rel.m2[j][0][p] = i8(int(rel.m2[j][0][p]) + za * zk)
					rel.m2[j][1][p] = i8(int(rel.m2[j][1][p]) + zb * zk)
					rel.m2[j][2][p] = i8(int(rel.m2[j][2][p]) + zc * zk)
				}
				p += 1
			}
		}
	}
}

gw_rel_top8 :: proc "contextless" (rel: ^GW_DictRelStats, j, n_dict: int, out_ids: ^[GW_TOP_F]u8) -> int {
	score: [GW_S]int
	id: [GW_S]int
	for i in 0..<n_dict {
		id[i] = i
		best := 0
		for ch in 0..<3 {
			s1 := int(gw_iabs32(i32(rel.m1[j][ch][i])))
			mx2 := 0
			for k in 0..<n_dict {
				if k == i { continue }
				v := int(gw_iabs32(i32(rel.m2[j][ch][gw_pair_index(i, k)])))
				if v > mx2 { mx2 = v }
			}
			if s1 + mx2 > best { best = s1 + mx2 }
		}
		score[i] = best
	}
	for i in 1..<n_dict {
		ki := id[i]
		kv := score[ki]
		p := i - 1
		for p >= 0 && (score[id[p]] < kv || (score[id[p]] == kv && id[p] > ki)) {
			id[p + 1] = id[p]
			p -= 1
		}
		id[p + 1] = ki
	}
	out_k := GW_TOP_F if GW_TOP_F < n_dict else n_dict
	for r in 0..<out_k { out_ids[r] = u8(id[r]) }
	for i in 1..<out_k {
		key := out_ids[i]
		p := i - 1
		for p >= 0 && out_ids[p] > key { out_ids[p + 1] = out_ids[p]; p -= 1 }
		out_ids[p + 1] = key
	}
	return out_k
}

GW_ShortlistView :: struct {
	pool:              GW_ShortlistPool,
	rel:               GW_DictRelStats,
	model:             [GW_L]GW_Winner,
	n_cand:            [GW_L]u8,
	fb_active:         [GW_L]bool,
	fb_count:          u8,
	fb_out_idx:        i32,
	n:                 i32,
	rel_n:             i32,
	commit_at:         i32,
	stage1_end:        i32,
	checks_done:       i32,
	fallback_triggers: i32,
}

gw_sv_reset :: proc "contextless" (sv: ^GW_ShortlistView, use_stage1: bool = true, s1_end: int = 16) {
	sv^ = {}
	for j in 0..<GW_L {
		for r in 0..<8 { sv.model[j].y[r] = 4 }
	}
	sv.fb_out_idx = -1
	sv.stage1_end = i32(s1_end) if use_stage1 else 0
	sv.commit_at = 64
}

gw_sv_seed :: proc "contextless" (sv: ^GW_ShortlistView, n_dict: int) {
	for j in 0..<GW_L {
		top: [GW_TOP_F]u8
		tk := gw_rel_top8(&sv.rel, j, n_dict, &top)
		c := 0
		for i in 0..<tk {
			for k in (i + 1)..<tk {
				for m in (k + 1)..<tk {
					sv.pool.slot[j][c] = GW_MiniHist{rows = 0, a = top[i], b = top[k], c = top[m], loss = 0}
					c += 1
				}
			}
		}
		sv.n_cand[j] = u8(c)
	}
	sv.rel = {}
}

gw_sv_step :: proc "contextless" (
	sv:              ^GW_ShortlistView,
	u:               u32,
	n_dict:          int,
	label:           u32,
	balance:         bool,
	enable_fallback: bool,
	fb_scratch:      ^GW_FallbackScratch,
	all_t:           []GW_Triple,
) -> GW_Pred {
	p: GW_Pred
	if n_dict < 3 { return p }
	all_count := len(all_t)

	if enable_fallback && sv.fb_out_idx >= 0 && fb_scratch != nil && all_count > 0 {
		j := int(sv.fb_out_idx)
		mass: [4]int
		votes: [4]int
		best := 10000
		unk := 0
		for k in 0..<all_count {
			sv.checks_done += 1
			rk := gw_triple_key(&all_t[k], u)
			e := int(fb_scratch.loss[k])
			if balance && e == 0 {
				gw_balanced_vote_one(fb_scratch, k, rk, &mass)
			}
			if e < best {
				best = e
				votes = {}
				unk = 0
			}
			if e == best {
				v := gw_fb_get_sym(fb_scratch, k, rk)
				if v >= 0 { votes[v] += 1 } else { unk += 1 }
			}
		}
		pick, nz := 0, 0
		tot := mass[0] + mass[1] + mass[2] + mass[3]
		if tot != 0 { votes = mass; unk = 0 }
		for i in 0..<4 {
			if votes[i] != 0 { nz += 1 }
			if votes[i] > votes[pick] { pick = i }
		}
		for o in 0..<GW_L {
			if o == j {
				p.word |= u32(pick) << uint(2 * o)
				if (!balance || tot != 0) && best == 0 && unk == 0 && nz == 1 {
					p.agreed |= u32(3) << uint(2 * o)
				}
				if best > 0 || (balance && tot == 0) {
					p.missing_hyp |= u32(3) << uint(2 * o)
				}
			} else {
				z := sv.model[o].y[gw_triple_key(&sv.model[o].q, u)]
				if z < 4 { p.word |= u32(z) << uint(2 * o) }
			}
		}
		yj := int((label >> uint(2 * j)) & 3)
		for k in 0..<all_count {
			rk := gw_triple_key(&all_t[k], u)
			v := gw_fb_get_sym(fb_scratch, k, rk)
			if v < 0 { gw_fb_set_sym(fb_scratch, k, rk, yj) }
			else if v != yj && fb_scratch.loss[k] < 255 { fb_scratch.loss[k] += 1 }
		}
		for o in 0..<GW_L {
			if o == j { continue }
			m := &sv.model[o]
			rk := gw_triple_key(&m.q, u)
			if m.y[rk] >= 4 { m.y[rk] = u8((label >> uint(2 * o)) & 3) }
		}
		sv.fb_count += 1
		if sv.fb_count >= 64 {
			bk := 0
			for k in 1..<all_count {
				if fb_scratch.loss[k] < fb_scratch.loss[bk] { bk = k }
			}
			sv.model[j].q = all_t[bk]
			for r in 0..<8 {
				s := gw_fb_get_sym(fb_scratch, bk, r)
				sv.model[j].y[r] = u8(s) if s >= 0 else 4
			}
			sv.fb_active[j] = false
			sv.fb_out_idx = -1
			sv.fb_count = 0
			fb_scratch^ = {}
			for o in 0..<GW_L {
				if sv.fb_active[o] { sv.fb_out_idx = i32(o); break }
			}
		}
		return p
	}

	if sv.n >= sv.commit_at {
		for j in 0..<GW_L {
			m := &sv.model[j]
			rk := gw_triple_key(&m.q, u)
			if m.y[rk] < 4 { p.word |= u32(m.y[rk]) << uint(2 * j) }
			else { m.y[rk] = u8((label >> uint(2 * j)) & 3) }
		}
		return p
	}

	if sv.rel_n < sv.stage1_end {
		for j in 0..<GW_L {
			p0, p1, b0, b1 := 0, 0, 0, 0
			for i in 0..<n_dict {
				zi := 1 if ((u >> uint(i)) & 1) != 0 else -1
				w0 := int(sv.rel.m1[j][0][i])
				w1 := int(sv.rel.m1[j][1][i])
				if gw_iabs32(i32(w0)) > gw_iabs32(i32(b0)) { b0 = w0; p0 = 1 if zi * w0 > 0 else 0 }
				if gw_iabs32(i32(w1)) > gw_iabs32(i32(b1)) { b1 = w1; p1 = 1 if zi * w1 > 0 else 0 }
			}
			p.word |= u32(p0 | (p1 << 1)) << uint(2 * j)
		}
		gw_rel_add(&sv.rel, u, n_dict, label)
		sv.rel_n += 1
		sv.n += 1
		if sv.rel_n == sv.stage1_end {
			gw_sv_seed(sv, n_dict)
		}
		return p
	}

	for j in 0..<GW_L {
		cnt := int(sv.n_cand[j])
		if cnt == 0 { continue }
		mass: [4]int
		votes: [4]int
		best := 10000
		unk := 0
		for k in 0..<cnt {
			sv.checks_done += 1
			mh := &sv.pool.slot[j][k]
			rk := gw_mh_key(mh, u)
			e := int(mh.loss)
			if balance && e == 0 {
				gw_balanced_vote_mini(mh, rk, &mass)
			}
			if e < best { best = e; votes = {}; unk = 0 }
			if e == best {
				v := gw_mh_get_sym(mh, rk)
				if v >= 0 { votes[v] += 1 } else { unk += 1 }
			}
		}
		pick, nz := 0, 0
		tot := mass[0] + mass[1] + mass[2] + mass[3]
		if tot != 0 { votes = mass; unk = 0 }
		for i in 0..<4 {
			if votes[i] != 0 { nz += 1 }
			if votes[i] > votes[pick] { pick = i }
		}
		p.word |= u32(pick) << uint(2 * j)
		if (!balance || tot != 0) && best == 0 && unk == 0 && nz == 1 && (sv.n - sv.stage1_end) >= 16 {
			p.agreed |= u32(3) << uint(2 * j)
		}
		if best > 0 || (balance && tot == 0) {
			p.missing_hyp |= u32(3) << uint(2 * j)
		}
	}
	for j in 0..<GW_L {
		cnt := int(sv.n_cand[j])
		yj := int((label >> uint(2 * j)) & 3)
		for k in 0..<cnt {
			mh := &sv.pool.slot[j][k]
			rk := gw_mh_key(mh, u)
			v := gw_mh_get_sym(mh, rk)
			if v < 0 { gw_mh_set_sym(mh, rk, yj) }
			else if v != yj && mh.loss < 255 { mh.loss += 1 }
		}
	}
	sv.n += 1
	if sv.n == sv.commit_at {
		for j in 0..<GW_L {
			cnt := int(sv.n_cand[j])
			if cnt == 0 { continue }
			bk := 0
			for k in 1..<cnt {
				if sv.pool.slot[j][k].loss < sv.pool.slot[j][bk].loss { bk = k }
			}
			bm := &sv.pool.slot[j][bk]
			sv.model[j].q = GW_Triple{bm.a, bm.b, bm.c}
			for r in 0..<8 {
				s := gw_mh_get_sym(bm, r)
				sv.model[j].y[r] = u8(s) if s >= 0 else 4
			}
			if enable_fallback && bm.loss > 0 {
				sv.fb_active[j] = true
				sv.fallback_triggers += 1
			}
		}
		if enable_fallback && fb_scratch != nil {
			for j in 0..<GW_L {
				if sv.fb_active[j] {
					sv.fb_out_idx = i32(j)
					sv.fb_count = 0
					fb_scratch^ = {}
					break
				}
			}
		}
	}
	return p
}

GW_Prop :: struct {
	m:     GW_Maj,
	score: int,
}

GW_CompactMoments :: struct {
	s:    [GW_L][3][GW_D]i16,
	pair: [GW_L][3][GW_PAIRS]i16,
}

gw_cm_add :: proc "contextless" (cm: ^GW_CompactMoments, x, y_in: u32, second: bool) {
	y := y_in
	z1: [GW_D]i8
	for i in 0..<GW_D { z1[i] = 1 if ((x >> uint(i)) & 1) != 0 else -1 }
	z2: [GW_PAIRS]i8
	if second {
		p := 0
		for i in 0..<GW_D {
			for k in (i + 1)..<GW_D {
				z2[p] = z1[i] * z1[k]
				p += 1
			}
		}
	}
	for j in 0..<GW_L {
		a := 1 if (y & 1) != 0 else -1
		b := 1 if (y & 2) != 0 else -1
		c := a * b
		y >>= 2
		for i in 0..<GW_D {
			cm.s[j][0][i] += i16(int(z1[i]) * a)
			cm.s[j][1][i] += i16(int(z1[i]) * b)
			cm.s[j][2][i] += i16(int(z1[i]) * c)
		}
		if second {
			for p in 0..<GW_PAIRS {
				cm.pair[j][0][p] += i16(int(z2[p]) * a)
				cm.pair[j][1][p] += i16(int(z2[p]) * b)
				cm.pair[j][2][p] += i16(int(z2[p]) * c)
			}
		}
	}
}

@(private)
gw_cm_project :: proc "contextless" (cm: ^GW_CompactMoments, j, r: int, m: GW_Maj) -> (out: GW_Maj, quality: int) {
	top := [5]int{-1, -1, -1, -1, -1}
	id: [5]int
	w: [GW_D]int
	norm: i64 = 0
	for k in 0..<GW_D {
		msk := m.mask & ~(u32(1) << uint(k))
		for msk != 0 {
			i := gw_ctz32(msk)
			msk &= msk - 1
			sgn := -1 if ((m.sgn >> uint(i)) & 1) != 0 else 1
			w[k] += sgn * int(cm.pair[j][r][gw_pair_index(k, i)])
		}
		norm += i64(w[k]) * i64(w[k])
		v := int(gw_iabs32(i32(w[k])))
		a := k
		for z in 0..<5 {
			if v > top[z] { v, top[z] = top[z], v; a, id[z] = id[z], a }
		}
	}
	sum := 0
	for k in id {
		out.mask |= u32(1) << uint(k)
		if w[k] < 0 { out.sgn |= u32(1) << uint(k) }
		sum += int(gw_iabs32(i32(w[k])))
	}
	gw_maj_fix(&out)
	quality = int((i64(sum) * i64(sum) * 10000) / norm) if norm != 0 else 0
	return out, quality
}

gw_cm_propose :: proc "contextless" (cm: ^GW_CompactMoments, p: []GW_Prop, cap: int, second, refine: bool, prop_ops: ^i32) -> int {
	n := 0
	for j in 0..<GW_L {
		for a in -2..=2 {
			for b in -2..=2 {
				for c in -2..=2 {
					if 25 * a + 5 * b + c <= 0 { continue }
					amax := GW_D if second else 0
					for anchor := -1; anchor < amax; anchor += 1 {
						if anchor >= 0 && (a * a + b * b + c * c != 1) { continue }
						prop_ops^ += 1
						w: [GW_D]int
						mx := [5]int{-1, -1, -1, -1, -1}
						ind: [5]int
						norm: i64 = 0
						for k in 0..<GW_D {
							v := 0
							if anchor < 0 {
								v = a * int(cm.s[j][0][k]) + b * int(cm.s[j][1][k]) + c * int(cm.s[j][2][k])
							} else if k != anchor {
								q := gw_pair_index(anchor, k)
								v = a * int(cm.pair[j][0][q]) + b * int(cm.pair[j][1][q]) + c * int(cm.pair[j][2][q])
							}
							w[k] = v
							norm += i64(v) * i64(v)
							av := int(gw_iabs32(i32(v)))
							z := k
							for i in 0..<5 {
								if av > mx[i] { av, mx[i] = mx[i], av; z, ind[i] = ind[i], z }
							}
						}
						if norm == 0 { continue }
						m: GW_Maj
						sum := 0
						for k in ind {
							m.mask |= u32(1) << uint(k)
							if w[k] < 0 { m.sgn |= u32(1) << uint(k) }
							sum += int(gw_iabs32(i32(w[k])))
						}
						gw_maj_fix(&m)
						score := int((i64(sum) * i64(sum) * 10000) / norm)
						if refine && anchor >= 0 {
							rr := 0 if a != 0 else (1 if b != 0 else 2)
							other, qa := gw_cm_project(cm, j, rr, m)
							back, qb := gw_cm_project(cm, j, rr, other)
							if qa != 0 && qb != 0 {
								m = back
								score = (qa + qb) / 2
							}
						}
						idx := 0
						for idx < n && !gw_maj_eq(p[idx].m, m) { idx += 1 }
						if idx == n && n == cap {
							if score <= p[n - 1].score { continue }
							idx -= 1
						} else if idx == n {
							n += 1
						} else if p[idx].score >= score {
							continue
						}
						p[idx] = GW_Prop{m = m, score = score}
						for idx > 0 && p[idx].score > p[idx - 1].score {
							p[idx], p[idx - 1] = p[idx - 1], p[idx]
							idx -= 1
						}
					}
				}
			}
		}
	}
	return n
}

GW_ShortlistSimLearner :: struct {
	mom:               [2]GW_CompactMoments,
	bank:              GW_Dict,
	before:            GW_Dict,
	v:                 [2]GW_ShortlistView,
	fb_scratch:        GW_FallbackScratch,
	all_t:             [GW_TRIPLES]GW_Triple,
	all_count:         i32,
	age:               i32,
	stable:            i32,
	high:              i32,
	shifts:            i32,
	errors:            [4]i32,
	pos:               i32,
	discover:          bool,
	calls:             i32,
	parked:            i32,
	errD:              i32,
	errL:              i32,
	recent:            [32]i32,
	sum:               i32,
	armed:             bool,
	w:                 [20][GW_D]i16,
	rng:               GW_Rng,
	total_proposals:   i32,
	total_checks:      i32,
	total_fb_triggers: i32,
	total_missing_hyp: i32,
}

gw_ssl_reset :: proc "contextless" (l: ^GW_ShortlistSimLearner) {
	l^ = {}
	gw_sv_reset(&l.v[0], true, 16)
	gw_sv_reset(&l.v[1], true, 16)
	l.discover = true
	l.rng = GW_Rng{x = 54597}
}

@(private)
gw_ssl_linear :: proc "contextless" (l: ^GW_ShortlistSimLearner, x, y: u32) -> u32 {
	res: u32 = 0
	for i in 0..<20 {
		z := 0
		for k in 0..<GW_D {
			z += int(l.w[i][k]) * (1 if ((x >> uint(k)) & 1) != 0 else -1)
		}
		if z > 0 { res |= u32(1) << uint(i) }
		target := 1 if ((y >> uint(i)) & 1) != 0 else -1
		if z * target < 12 {
			for k in 0..<GW_D {
				l.w[i][k] += i16(target * (1 if ((x >> uint(k)) & 1) != 0 else -1))
			}
		}
	}
	return res
}

@(private)
gw_ssl_restart :: proc "contextless" (l: ^GW_ShortlistSimLearner) {
	l.all_count = 0
	for i in 0..<l.bank.n {
		for j in (i + 1)..<l.bank.n {
			for k in (j + 1)..<l.bank.n {
				l.all_t[l.all_count] = GW_Triple{u8(i), u8(j), u8(k)}
				l.all_count += 1
			}
		}
	}
	l.total_fb_triggers += l.v[0].fallback_triggers + l.v[1].fallback_triggers
	l.total_checks += l.v[0].checks_done + l.v[1].checks_done
	gw_sv_reset(&l.v[0], true, 16)
	gw_sv_reset(&l.v[1], true, 16)
	l.fb_scratch = {}
	l.stable = 0; l.pos = 0; l.high = 0; l.sum = 0; l.armed = false
	l.recent = {}; l.errors = {}
}

@(private)
gw_sort_props :: proc "contextless" (p: []GW_Prop) {
	for i in 1..<len(p) {
		key := p[i]
		j := i - 1
		for j >= 0 && (p[j].score < key.score || (p[j].score == key.score && gw_maj_lt(key.m, p[j].m))) {
			p[j + 1] = p[j]
			j -= 1
		}
		p[j + 1] = key
	}
}

@(private)
gw_ssl_grow :: proc "contextless" (l: ^GW_ShortlistSimLearner, second, refine: bool) {
	p: [128]GW_Prop
	n := gw_cm_propose(&l.mom[0], p[:], 64, second, refine, &l.total_proposals)
	n += gw_cm_propose(&l.mom[1], p[n:], 64, second, refine, &l.total_proposals)
	gw_sort_props(p[:n])
	d: GW_Dict
	for j in 0..<n {
		if d.n >= 12 { break }
		if !gw_dict_has(&d, p[j].m) { d.f[d.n] = p[j].m; d.n += 1 }
	}
	for i in 0..<l.before.n {
		if d.n >= GW_S { break }
		if !gw_dict_has(&d, l.before.f[i]) { d.f[d.n] = l.before.f[i]; d.n += 1 }
	}
	same := d.n == l.bank.n
	for k in 0..<d.n {
		if !gw_dict_has(&l.bank, d.f[k]) { same = false }
	}
	if !same {
		l.bank = d
		gw_ssl_restart(l)
	}
}

// policy: 0=short_bal, 1=short_plain, 2=short_plain_fb, 3=shelter_keep_fb, 4=shelter_disc_fb, 5=erase_fb, 6=reuse_1st_fb
gw_ssl_step :: proc "contextless" (l: ^GW_ShortlistSimLearner, x: u32, c: int, y: u32, policy: int) -> GW_Pred {
	balance   := (policy == 0 || policy == 3 || policy == 4 || policy == 5 || policy == 6)
	enable_fb := (policy >= 2)
	second    := (policy != 6)
	refine    := (policy != 6)
	hedge     := (policy == 3 || policy == 4)
	discard   := (policy == 4)
	erase     := (policy == 5)

	fb_ptr: ^GW_FallbackScratch = &l.fb_scratch if enable_fb else nil
	z := gw_sv_step(&l.v[c], gw_dict_eval(&l.bank, x), l.bank.n, y, balance, enable_fb, fb_ptr, l.all_t[:int(l.all_count)])
	if z.missing_hyp != 0 {
		l.total_missing_hyp += i32(gw_pop32(z.missing_hyp) / 2)
	}
	if l.all_count == 0 {
		z.word = gw_ssl_linear(l, x, y)
		z.agreed = 0
	} else if hedge && l.age < 512 {
		proxy := (l.age >= 32 && l.errD > 7 * l.age && l.errL + 8 < l.errD)
		raw := gw_ssl_linear(l, x, y)
		l.errD += i32(gw_pop32(z.word ~ y))
		l.errL += i32(gw_pop32(raw ~ y))
		if proxy { z = GW_Pred{word = raw, agreed = 0, missing_hyp = z.missing_hyp}; l.calls += 1 }
		if discard && l.age == 511 && l.errD > 7 * 512 { l.before = {}; l.parked += 1 }
	}
	e := i32(gw_pop32(z.word ~ y))
	l.high += e - l.errors[l.pos]
	l.errors[l.pos] = e
	l.pos = (l.pos + 1) % 4
	ridx := l.stable % 32
	l.sum += e - l.recent[ridx]
	l.recent[ridx] = e
	l.age += 1
	l.stable += 1
	if l.stable >= 96 && l.sum <= 100 { l.armed = true }
	if l.discover && l.age <= 2048 { gw_cm_add(&l.mom[c], x, y, second) }
	if l.discover && (l.age == 512 || l.age == 1024 || l.age == 2048) {
		if l.all_count != 0 && l.stable >= 128 && l.sum <= 3 { l.discover = false }
		else { gw_ssl_grow(l, second, refine) }
	}
	if l.age == 2048 { l.discover = false }
	if l.bank.n != 0 && l.armed && l.high >= 34 {
		l.shifts += 1
		if erase { l.bank = {} }
		l.before = l.bank
		l.errD = 0; l.errL = 0
		gw_ssl_restart(l)
		l.age = 0
		l.mom[0] = {}; l.mom[1] = {}
		l.discover = true
	}
	return z
}

// ── TinyWing (v4): 40,220 B exact (5.52x smaller than Lacey's 221,952 B!) ──

GW_TinyMoments :: struct {
	s:        [2][GW_L][3][GW_D]i16,
	pair:     [GW_L][3][GW_PAIRS]i16,
	pair_ctx: u8,
}

gw_tm_add :: proc "contextless" (tm: ^GW_TinyMoments, x: u32, c: int, y_in: u32, second: bool) {
	y := y_in
	z1: [GW_D]i8
	for i in 0..<GW_D { z1[i] = 1 if ((x >> uint(i)) & 1) != 0 else -1 }
	do_p := second && (c == int(tm.pair_ctx))
	z2: [GW_PAIRS]i8
	if do_p {
		p := 0
		for i in 0..<GW_D {
			for k in (i + 1)..<GW_D { z2[p] = z1[i] * z1[k]; p += 1 }
		}
	}
	for j in 0..<GW_L {
		a := 1 if (y & 1) != 0 else -1
		b := 1 if (y & 2) != 0 else -1
		ab := a * b
		y >>= 2
		for i in 0..<GW_D {
			tm.s[c][j][0][i] += i16(int(z1[i]) * a)
			tm.s[c][j][1][i] += i16(int(z1[i]) * b)
			tm.s[c][j][2][i] += i16(int(z1[i]) * ab)
		}
		if do_p {
			for p in 0..<GW_PAIRS {
				tm.pair[j][0][p] += i16(int(z2[p]) * a)
				tm.pair[j][1][p] += i16(int(z2[p]) * b)
				tm.pair[j][2][p] += i16(int(z2[p]) * ab)
			}
		}
	}
}

@(private)
gw_tm_project :: proc "contextless" (tm: ^GW_TinyMoments, oj, r: int, m: GW_Maj) -> (out: GW_Maj, quality: int) {
	top := [5]int{-1, -1, -1, -1, -1}
	id: [5]int
	w: [GW_D]int
	norm: i64 = 0
	for k in 0..<GW_D {
		msk := m.mask & ~(u32(1) << uint(k))
		for msk != 0 {
			i := gw_ctz32(msk)
			msk &= msk - 1
			sgn := -1 if ((m.sgn >> uint(i)) & 1) != 0 else 1
			w[k] += sgn * int(tm.pair[oj][r][gw_pair_index(k, i)])
		}
		norm += i64(w[k]) * i64(w[k])
		v := int(gw_iabs32(i32(w[k])))
		a := k
		for z in 0..<5 {
			if v > top[z] { v, top[z] = top[z], v; a, id[z] = id[z], a }
		}
	}
	sum := 0
	for k in id {
		out.mask |= u32(1) << uint(k)
		if w[k] < 0 { out.sgn |= u32(1) << uint(k) }
		sum += int(gw_iabs32(i32(w[k])))
	}
	gw_maj_fix(&out)
	quality = int((i64(sum) * i64(sum) * 10000) / norm) if norm != 0 else 0
	return out, quality
}

gw_tm_propose :: proc "contextless" (tm: ^GW_TinyMoments, p: []GW_Prop, cap: int, second, refine: bool) -> int {
	n := 0
	push :: proc "contextless" (p: []GW_Prop, n: ^int, cap: int, m: GW_Maj, score: int) {
		i := 0
		for i < n^ && !gw_maj_eq(p[i].m, m) { i += 1 }
		if i == n^ && n^ == cap {
			if score <= p[n^ - 1].score { return }
			i -= 1
		} else if i == n^ {
			n^ += 1
		} else if p[i].score >= score {
			return
		}
		p[i] = GW_Prop{m = m, score = score}
		for i > 0 && p[i].score > p[i - 1].score {
			p[i], p[i - 1] = p[i - 1], p[i]
			i -= 1
		}
	}
	for c in 0..<2 {
		for j in 0..<GW_L {
			for a in -2..=2 {
				for b in -2..=2 {
					for g in -2..=2 {
						if 25 * a + 5 * b + g <= 0 { continue }
						w: [GW_D]int
						mx := [5]int{-1, -1, -1, -1, -1}
						ind: [5]int
						norm: i64 = 0
						for k in 0..<GW_D {
							v := a * int(tm.s[c][j][0][k]) + b * int(tm.s[c][j][1][k]) + g * int(tm.s[c][j][2][k])
							w[k] = v
							norm += i64(v) * i64(v)
							av := int(gw_iabs32(i32(v)))
							z := k
							for i in 0..<5 {
								if av > mx[i] { av, mx[i] = mx[i], av; z, ind[i] = ind[i], z }
							}
						}
						if norm == 0 { continue }
						m: GW_Maj
						sum := 0
						for k in ind {
							m.mask |= u32(1) << uint(k)
							if w[k] < 0 { m.sgn |= u32(1) << uint(k) }
							sum += int(gw_iabs32(i32(w[k])))
						}
						gw_maj_fix(&m)
						push(p, &n, cap, m, int((i64(sum) * i64(sum) * 10000) / norm))
					}
				}
			}
		}
	}
	if second {
		for oj in 0..<GW_L {
			for r in 0..<3 {
				for anchor in 0..<GW_D {
					w: [GW_D]int
					mx := [5]int{-1, -1, -1, -1, -1}
					ind: [5]int
					norm: i64 = 0
					for k in 0..<GW_D {
						v := 0 if k == anchor else int(tm.pair[oj][r][gw_pair_index(anchor, k)])
						w[k] = v
						norm += i64(v) * i64(v)
						av := int(gw_iabs32(i32(v)))
						z := k
						for i in 0..<5 {
							if av > mx[i] { av, mx[i] = mx[i], av; z, ind[i] = ind[i], z }
						}
					}
					if norm == 0 { continue }
					m: GW_Maj
					sum := 0
					for k in ind {
						m.mask |= u32(1) << uint(k)
						if w[k] < 0 { m.sgn |= u32(1) << uint(k) }
						sum += int(gw_iabs32(i32(w[k])))
					}
					gw_maj_fix(&m)
					score := int((i64(sum) * i64(sum) * 10000) / norm)
					if refine {
						other, qa := gw_tm_project(tm, oj, r, m)
						back, qb := gw_tm_project(tm, oj, r, other)
						if qa != 0 && qb != 0 {
							m = back
							score = (qa + qb) / 2
						}
					}
					push(p, &n, cap, m, score)
				}
			}
		}
	}
	return n
}

GW_TinyScratch :: struct #raw_union {
	rel: GW_DictRelStats,
	fb:  GW_FallbackScratch,
}
#assert(size_of(GW_TinyScratch) == 10120)

GW_TinyWing :: struct {
	mom:              GW_TinyMoments,
	pool:             [2]GW_ShortlistPool,
	scratch:          GW_TinyScratch,
	bank:             [GW_S]GW_Maj,
	before:           [GW_S]GW_Maj,
	bank_n:           u8,
	before_n:         u8,
	model:            [2][GW_L]GW_Winner,
	n_cand:           [2][GW_L]u8,
	bal_ok:           [2][GW_L]bool,
	fb_mask:          [2]u8,
	fb_need:          [2]u16,
	rel_ctx:          i8,
	fb_ctx:           i8,
	fb_out:           i8,
	rel_n:            u8,
	fb_cnt:           u8,
	view_n:           [2]u8,
	age:              i16,
	stable:           i16,
	high:             i16,
	shifts:           i16,
	errors:           [4]u8,
	pos:              u8,
	recent:           [32]u8,
	sum:              i16,
	discover:         bool,
	armed:            bool,
	errD:             i16,
	errL:             i16,
	w:                [20][GW_D]i16,
	calls:            i32,
	self_unbal_flips: i32,
	fb_triggers:      i32,
	stage1_end:       u8,
	commit_at:        u8,
	use_bal_init:     u8,
	use_fb:           u8,
	use_shelter:      u8,
	use_second:       u8,
	pad_end:          u8,
}
#assert(size_of(GW_TinyWing) <= 40960)

gw_tw_reset :: proc "contextless" (tw: ^GW_TinyWing, bal_init := true, enable_fb := true, shelter := true, second := true) {
	tw^ = {}
	tw.use_bal_init = 1 if bal_init else 0
	tw.use_fb       = 1 if enable_fb else 0
	tw.use_shelter  = 1 if shelter else 0
	tw.use_second   = 1 if second else 0
	tw.stage1_end   = 36
	tw.commit_at    = 96
	tw.discover     = true
	tw.rel_ctx      = -1
	tw.fb_ctx       = -1
	tw.fb_out       = -1
	for c in 0..<2 {
		for j in 0..<GW_L {
			tw.bal_ok[c][j] = bal_init
			for r in 0..<8 { tw.model[c][j].y[r] = 4 }
		}
	}
}

gw_tw_has_in :: proc "contextless" (arr: []GW_Maj, m_in: GW_Maj) -> bool {
	m := m_in
	gw_maj_fix(&m)
	for x in arr {
		if gw_maj_eq(x, m) { return true }
	}
	return false
}

@(private)
gw_tw_eval_bank :: proc "contextless" (tw: ^GW_TinyWing, x: u32) -> u32 {
	u: u32 = 0
	for i in 0..<int(tw.bank_n) {
		u |= u32(gw_maj_eval_bit(tw.bank[i], x)) << uint(i)
	}
	return u
}

@(private)
gw_tw_restart :: proc "contextless" (tw: ^GW_TinyWing) {
	for c in 0..<2 {
		tw.view_n[c] = 0
		tw.fb_need[c] = 0
		for j in 0..<GW_L {
			tw.n_cand[c][j] = 0
			tw.bal_ok[c][j] = (tw.use_bal_init != 0)
			for r in 0..<8 { tw.model[c][j].y[r] = 4 }
		}
		tw.pool[c] = {}
	}
	tw.rel_ctx = -1; tw.fb_ctx = -1; tw.fb_out = -1; tw.rel_n = 0; tw.fb_cnt = 0
	tw.scratch.fb = {}
	tw.stable = 0; tw.pos = 0; tw.high = 0; tw.sum = 0; tw.armed = false
	tw.recent = {}; tw.errors = {}
}

@(private)
gw_tw_grow :: proc "contextless" (tw: ^GW_TinyWing) {
	p: [96]GW_Prop
	n := gw_tm_propose(&tw.mom, p[:], 96, tw.use_second != 0, true)
	gw_sort_props(p[:n])
	d: [GW_S]GW_Maj
	dn := 0
	for j in 0..<n {
		if dn >= 12 { break }
		if !gw_tw_has_in(d[:dn], p[j].m) { d[dn] = p[j].m; dn += 1 }
	}
	for i in 0..<int(tw.before_n) {
		if dn >= GW_S { break }
		if !gw_tw_has_in(d[:dn], tw.before[i]) { d[dn] = tw.before[i]; dn += 1 }
	}
	same := (dn == int(tw.bank_n))
	for k in 0..<dn {
		if !gw_tw_has_in(tw.bank[:int(tw.bank_n)], d[k]) { same = false }
	}
	if !same {
		tw.bank = d
		tw.bank_n = u8(dn)
		gw_tw_restart(tw)
	}
}

@(private)
gw_tw_linear :: proc "contextless" (tw: ^GW_TinyWing, x, y: u32) -> u32 {
	res: u32 = 0
	for i in 0..<20 {
		z := 0
		for k in 0..<GW_D { z += int(tw.w[i][k]) * (1 if ((x >> uint(k)) & 1) != 0 else -1) }
		if z > 0 { res |= u32(1) << uint(i) }
		tg := 1 if ((y >> uint(i)) & 1) != 0 else -1
		if z * tg < 12 {
			for k in 0..<GW_D { tw.w[i][k] += i16(tg * (1 if ((x >> uint(k)) & 1) != 0 else -1)) }
		}
	}
	return res
}

@(private)
gw_tw_seed_pool :: proc "contextless" (tw: ^GW_TinyWing, c: int) {
	for j in 0..<GW_L {
		top: [GW_TOP_F]u8
		tk := gw_rel_top8(&tw.scratch.rel, j, int(tw.bank_n), &top)
		cnt := 0
		for i in 0..<tk {
			for k in (i + 1)..<tk {
				for m in (k + 1)..<tk {
					tw.pool[c].slot[j][cnt] = GW_MiniHist{rows = 0, a = top[i], b = top[k], c = top[m], loss = 0}
					cnt += 1
				}
			}
		}
		tw.n_cand[c][j] = u8(cnt)
	}
	tw.rel_ctx = -1; tw.rel_n = 0
	tw.scratch.fb = {}
}

gw_tw_step :: proc "contextless" (tw: ^GW_TinyWing, x: u32, c: int, y: u32) -> GW_Pred {
	p: GW_Pred
	u := gw_tw_eval_bank(tw, x)
	bn := int(tw.bank_n)
	if bn >= 3 {
		if tw.use_fb != 0 && int(tw.fb_ctx) == c && tw.fb_out >= 0 {
			j := int(tw.fb_out)
			mass: [4]int
			votes: [4]int
			best := 10000
			unk := 0
			kc := 0
			for a in 0..<bn {
				for b in (a + 1)..<bn {
					for d in (b + 1)..<bn {
						rk := int(((u >> uint(a)) & 1) | (((u >> uint(b)) & 1) << 1) | (((u >> uint(d)) & 1) << 2))
						e := int(tw.scratch.fb.loss[kc])
						if tw.bal_ok[c][j] && e == 0 {
							gw_balanced_vote_one(&tw.scratch.fb, kc, rk, &mass)
						}
						if e < best { best = e; votes = {}; unk = 0 }
						if e == best {
							v := gw_fb_get_sym(&tw.scratch.fb, kc, rk)
							if v >= 0 { votes[v] += 1 } else { unk += 1 }
						}
						kc += 1
					}
				}
			}
			tot := mass[0] + mass[1] + mass[2] + mass[3]
			nz, pick := 0, 0
			if tw.bal_ok[c][j] && best == 0 && tot == 0 {
				tw.bal_ok[c][j] = false
				tw.self_unbal_flips += 1
			} else if tot != 0 {
				votes = mass; unk = 0
			}
			for i in 0..<4 {
				if votes[i] != 0 { nz += 1 }
				if votes[i] > votes[pick] { pick = i }
			}
			for o in 0..<GW_L {
				if o == j {
					p.word |= u32(pick) << uint(2 * o)
					if best == 0 && unk == 0 && nz == 1 { p.agreed |= u32(3) << uint(2 * o) }
					if best > 0 { p.missing_hyp |= u32(3) << uint(2 * o) }
				} else {
					z := tw.model[c][o].y[gw_triple_key(&tw.model[c][o].q, u)]
					if z < 4 { p.word |= u32(z) << uint(2 * o) }
				}
			}
			yj := int((y >> uint(2 * j)) & 3)
			kc = 0
			for a in 0..<bn {
				for b in (a + 1)..<bn {
					for d in (b + 1)..<bn {
						rk := int(((u >> uint(a)) & 1) | (((u >> uint(b)) & 1) << 1) | (((u >> uint(d)) & 1) << 2))
						v := gw_fb_get_sym(&tw.scratch.fb, kc, rk)
						if v < 0 { gw_fb_set_sym(&tw.scratch.fb, kc, rk, yj) }
						else if v != yj && tw.scratch.fb.loss[kc] < 255 { tw.scratch.fb.loss[kc] += 1 }
						kc += 1
					}
				}
			}
			for o in 0..<GW_L {
				if o == j { continue }
				m := &tw.model[c][o]
				rk := gw_triple_key(&m.q, u)
				if m.y[rk] >= 4 { m.y[rk] = u8((y >> uint(2 * o)) & 3) }
			}
			tw.fb_cnt += 1
			if tw.fb_cnt >= 64 {
				bk := 0
				for k in 1..<kc {
					if tw.scratch.fb.loss[k] < tw.scratch.fb.loss[bk] { bk = k }
				}
				idx := 0
				for a in 0..<bn {
					for b in (a + 1)..<bn {
						for d in (b + 1)..<bn {
							if idx == bk { tw.model[c][j].q = GW_Triple{u8(a), u8(b), u8(d)} }
							idx += 1
						}
					}
				}
				for r in 0..<8 {
					sv := gw_fb_get_sym(&tw.scratch.fb, bk, r)
					tw.model[c][j].y[r] = u8(sv) if sv >= 0 else 4
				}
				tw.fb_need[c] &= ~(u16(1) << uint(j))
				tw.fb_ctx = -1; tw.fb_out = -1; tw.fb_cnt = 0
				tw.scratch.fb = {}
			}
		} else if tw.view_n[c] >= tw.commit_at {
			for j in 0..<GW_L {
				m := &tw.model[c][j]
				rk := gw_triple_key(&m.q, u)
				if m.y[rk] < 4 { p.word |= u32(m.y[rk]) << uint(2 * j) }
				else { m.y[rk] = u8((y >> uint(2 * j)) & 3) }
			}
			if tw.use_fb != 0 && tw.rel_ctx < 0 && tw.fb_ctx < 0 {
				outer: for cc in 0..<2 {
					for j in 0..<GW_L {
						if (tw.fb_need[cc] & (u16(1) << uint(j))) != 0 {
							tw.fb_ctx = i8(cc); tw.fb_out = i8(j); tw.fb_cnt = 0; tw.scratch.fb = {}
							break outer
						}
					}
				}
			}
		} else if tw.n_cand[c][0] == 0 {
			if tw.rel_ctx < 0 && tw.fb_ctx < 0 {
				tw.rel_ctx = i8(c); tw.rel_n = 0; tw.scratch.rel = {}
			}
			if int(tw.rel_ctx) == c {
				for j in 0..<GW_L {
					p0, p1, b0, b1 := 0, 0, 0, 0
					for i in 0..<bn {
						zi := 1 if ((u >> uint(i)) & 1) != 0 else -1
						w0 := int(tw.scratch.rel.m1[j][0][i])
						w1 := int(tw.scratch.rel.m1[j][1][i])
						if gw_iabs32(i32(w0)) > gw_iabs32(i32(b0)) { b0 = w0; p0 = 1 if zi * w0 > 0 else 0 }
						if gw_iabs32(i32(w1)) > gw_iabs32(i32(b1)) { b1 = w1; p1 = 1 if zi * w1 > 0 else 0 }
					}
					p.word |= u32(p0 | (p1 << 1)) << uint(2 * j)
				}
				gw_rel_add(&tw.scratch.rel, u, bn, y)
				tw.view_n[c] += 1
				tw.rel_n += 1
				if tw.rel_n == tw.stage1_end { gw_tw_seed_pool(tw, c) }
			} else {
				p.word = 0
			}
		} else {
			for j in 0..<GW_L {
				cnt := int(tw.n_cand[c][j])
				mass: [4]int
				votes: [4]int
				best := 10000
				unk := 0
				for k in 0..<cnt {
					mh := &tw.pool[c].slot[j][k]
					rk := gw_mh_key(mh, u)
					e := int(mh.loss)
					if tw.bal_ok[c][j] && e == 0 {
						gw_balanced_vote_mini(mh, rk, &mass)
					}
					if e < best { best = e; votes = {}; unk = 0 }
					if e == best {
						v := gw_mh_get_sym(mh, rk)
						if v >= 0 { votes[v] += 1 } else { unk += 1 }
					}
				}
				tot := mass[0] + mass[1] + mass[2] + mass[3]
				nz, pick := 0, 0
				if tw.bal_ok[c][j] && best == 0 && tot == 0 {
					tw.bal_ok[c][j] = false
					tw.self_unbal_flips += 1
				} else if tot != 0 {
					votes = mass; unk = 0
				}
				for i in 0..<4 {
					if votes[i] != 0 { nz += 1 }
					if votes[i] > votes[pick] { pick = i }
				}
				p.word |= u32(pick) << uint(2 * j)
				if best == 0 && unk == 0 && nz == 1 && (int(tw.view_n[c]) - int(tw.stage1_end)) >= 20 {
					p.agreed |= u32(3) << uint(2 * j)
				}
				if best > 0 { p.missing_hyp |= u32(3) << uint(2 * j) }
			}
			for j in 0..<GW_L {
				cnt := int(tw.n_cand[c][j])
				yj := int((y >> uint(2 * j)) & 3)
				for k in 0..<cnt {
					mh := &tw.pool[c].slot[j][k]
					rk := gw_mh_key(mh, u)
					v := gw_mh_get_sym(mh, rk)
					if v < 0 { gw_mh_set_sym(mh, rk, yj) }
					else if v != yj && mh.loss < 255 { mh.loss += 1 }
				}
			}
			tw.view_n[c] += 1
			if tw.view_n[c] == tw.commit_at {
				for j in 0..<GW_L {
					cnt := int(tw.n_cand[c][j])
					bk := 0
					for k in 1..<cnt {
						if tw.pool[c].slot[j][k].loss < tw.pool[c].slot[j][bk].loss { bk = k }
					}
					bm := &tw.pool[c].slot[j][bk]
					tw.model[c][j].q = GW_Triple{bm.a, bm.b, bm.c}
					for r in 0..<8 {
						sv := gw_mh_get_sym(bm, r)
						tw.model[c][j].y[r] = u8(sv) if sv >= 0 else 4
					}
					if tw.use_fb != 0 && bm.loss > 0 {
						tw.fb_need[c] |= u16(1) << uint(j)
						tw.fb_triggers += 1
					}
				}
			}
		}
	}
	if bn < 3 {
		p.word = gw_tw_linear(tw, x, y)
		p.agreed = 0
	} else if tw.use_shelter != 0 && tw.age < 512 {
		proxy := (int(tw.age) >= 32 && int(tw.errD) > 7 * int(tw.age) && int(tw.errL) + 8 < int(tw.errD))
		raw := gw_tw_linear(tw, x, y)
		tw.errD += i16(gw_pop32(p.word ~ y))
		tw.errL += i16(gw_pop32(raw ~ y))
		if proxy { p.word = raw; p.agreed = 0; tw.calls += 1 }
	}
	e := gw_pop32(p.word ~ y)
	tw.high += i16(e) - i16(tw.errors[tw.pos])
	tw.errors[tw.pos] = u8(e)
	tw.pos = (tw.pos + 1) & 3
	tw.sum += i16(e) - i16(tw.recent[tw.stable & 31])
	tw.recent[tw.stable & 31] = u8(e)
	tw.age += 1
	tw.stable += 1
	if tw.stable >= 96 && tw.sum <= 100 { tw.armed = true }
	if tw.discover && tw.age <= 2048 { gw_tm_add(&tw.mom, x, c, y, tw.use_second != 0) }
	if tw.discover && (tw.age == 512 || tw.age == 1024 || tw.age == 2048) {
		if bn >= 3 && tw.stable >= 128 && tw.sum <= 3 { tw.discover = false }
		else { gw_tw_grow(tw) }
	}
	if tw.age == 2048 { tw.discover = false }
	if tw.bank_n != 0 && tw.armed && tw.high >= 34 {
		tw.shifts += 1
		tw.before = tw.bank
		tw.before_n = tw.bank_n
		tw.errD = 0; tw.errL = 0
		gw_tw_restart(tw)
		tw.age = 0
		tw.mom = {}
		tw.discover = true
	}
	return p
}

// ── MetaWingV4: Live Unsegmented 9-Regime Streaming Meta-Plasticity ──

GW_PolySkill :: struct {
	kind: u8, // 0=none, 1=maj_prod(1..4), 2=lut6
	f:    [4]GW_Maj,
	k:    u8,
	lut:  GW_SupportLut6,
}

gw_ps_eval_pm1 :: proc "contextless" (ps: ^GW_PolySkill, x: u32) -> int {
	if ps.kind == 1 { return gw_eval_maj_k_pm1(x, ps.f[:int(ps.k)]) }
	if ps.kind == 2 { return gw_lut6_eval_pm1(&ps.lut, x) }
	return 1
}

gw_ps_eq :: proc "contextless" (a, b: ^GW_PolySkill) -> bool {
	if a.kind != b.kind { return false }
	if a.kind == 1 {
		if a.k != b.k { return false }
		for i in 0..<int(a.k) {
			if !gw_maj_eq(a.f[i], b.f[i]) { return false }
		}
		return true
	}
	return gw_lut6_eq(&a.lut, &b.lut)
}

GW_MetaWingV4 :: struct {
	active:        GW_PolySkill,
	active_flip:   int,
	shelter:       [16]GW_PolySkill,
	shelter_flip:  [16]int,
	sn:            int,
	phase:         int,
	age:           int,
	win:           [32]int,
	wpos:          int,
	wsum:          int,
	alarms:        int,
	shelter_hits:  int,
	compute_cost:  i64,
	mw_win:        [2][3]int,
	mw_tot:        [2]int,
	op_wins:       [5]int,
	shelter_score: [16]int,
	bt12:          GW_BoolTensor12,
	bt3:           GW_BoolTensor3,
	bt4:           GW_BoolTensor4,
	cand_lut:      GW_SupportLut6,
	cands:         [5]GW_PolySkill,
	cand_ok:       [5]int,
	cand_tot:      [5]int,
	cand_flip:     [5]int,
	cand_tried:    int,
	lut_started:   int,
}

gw_mw_reset :: proc "contextless" (mv: ^GW_MetaWingV4) {
	mv^ = {}
	mv.active_flip = 1
	mv.phase = 1
	for i in 0..<5 { mv.cand_flip[i] = 1 }
}

gw_mw_add_shelter :: proc "contextless" (mv: ^GW_MetaWingV4, sk: ^GW_PolySkill, fl: int) {
	for i in 0..<mv.sn {
		if gw_ps_eq(&mv.shelter[i], sk) { mv.shelter_flip[i] = fl; return }
	}
	if mv.sn < 16 {
		mv.shelter[mv.sn] = sk^
		mv.shelter_flip[mv.sn] = fl
		mv.sn += 1
	}
}

gw_mw_step :: proc "contextless" (mv: ^GW_MetaWingV4, x: u32, y_pm1: int, mode: int) -> int {
	pred := 1 if mv.active.kind == 0 else gw_ps_eval_pm1(&mv.active, x) * mv.active_flip
	miss := 1 if pred != y_pm1 else 0

	if mv.phase == 0 {
		mv.wsum += miss - mv.win[mv.wpos]
		mv.win[mv.wpos] = miss
		mv.wpos = (mv.wpos + 1) & 31
		mv.age += 1
		if mv.age >= 64 && mv.wsum >= 9 {
			mv.alarms += 1
			mv.phase = 1; mv.age = 0; mv.wsum = 0; mv.win = {}
			mv.bt12 = {}; mv.bt3 = {}; mv.bt4 = {}; mv.cand_lut = {}
			for i in 0..<5 { mv.cands[i] = {}; mv.cand_ok[i] = 0; mv.cand_tot[i] = 0; mv.cand_flip[i] = 1 }
			mv.shelter_score = {}; mv.cand_tried = 0; mv.lut_started = 0
		}
		return pred
	}

	mv.age += 1
	if mode == 0 && mv.sn > 0 && mv.age <= 64 {
		for i in 0..<mv.sn {
			if gw_ps_eval_pm1(&mv.shelter[i], x) == y_pm1 { mv.shelter_score[i] += 1 }
			else { mv.shelter_score[i] -= 1 }
		}
		if mv.age == 64 {
			mv.compute_cost += 12
			best_i, best_m := 0, 0
			for i in 0..<mv.sn {
				m := int(gw_iabs32(i32(mv.shelter_score[i])))
				if m > best_m { best_m = m; best_i = i }
			}
			if best_m >= 52 {
				mv.active = mv.shelter[best_i]
				mv.active_flip = 1 if mv.shelter_score[best_i] >= 0 else -1
				mv.shelter_hits += 1
				mv.phase = 0; mv.age = 0; mv.wsum = 0; mv.win = {}
				return pred
			}
		}
	}

	need_c12 := (mode == 0 && mv.age <= 2048) || (mode >= 1 && mode <= 3)
	if need_c12 { gw_bt12_add(&mv.bt12, x, y_pm1) }
	if mode == 4 && mv.age <= 2048 { gw_bt3_add(&mv.bt3, x, y_pm1) }
	if mode == 5 && mv.age <= 2048 { gw_bt4_add(&mv.bt4, x, y_pm1) }
	if mode == 0 && mv.lut_started != 0 && mv.age <= 1536 { gw_lut6_observe(&mv.cand_lut, x, y_pm1) }

	k_all := [5]int{1, 3, 5, 7, 9}
	k5 := [1]int{5}

	if mode >= 1 && mv.age == 2048 {
		switch mode {
		case 1:
			mv.compute_cost += 24
			m1: [GW_D]i64
			for i in 0..<GW_D { m1[i] = i64(mv.bt12.m1[i]) }
			kh, _ := gw_infer_width_mf(&m1, k_all[:], 0)
			vv: [GW_D]i8
			mv.active = GW_PolySkill{kind = 1, k = 1}
			mv.active.f[0] = gw_top_k_maj(&m1, kh, &vv)
			mv.active_flip = 1
		case 2:
			mv.compute_cost += 64
			vars: [6]u8
			gw_lut6_propose_support(&mv.bt12, 6, &vars)
			mv.active = GW_PolySkill{kind = 2}
			gw_lut6_init_support(&mv.active.lut, vars[:], 6)
			mv.phase = 3; mv.age = 0
			return pred
		case 3:
			mv.compute_cost += 276
			pr := gw_discover_2xor(&mv.bt12, k_all[:], 0, 2, 16)
			mv.active = GW_PolySkill{kind = 1, k = 2}
			mv.active.f[0] = pr.a; mv.active.f[1] = pr.b; mv.active_flip = 1
		case 4:
			mv.compute_cost += 2024
			tr := gw_discover_3xor(&mv.bt3, k5[:], 0, 2, 16)
			mv.active = GW_PolySkill{kind = 1, k = 3}
			mv.active.f[0] = tr.a; mv.active.f[1] = tr.b; mv.active.f[2] = tr.c; mv.active_flip = 1
		case 5:
			mv.compute_cost += 10626
			qr := gw_discover_4xor(&mv.bt4, 3, false, 16)
			mv.active = GW_PolySkill{kind = 1, k = 4, f = qr.f}
			mv.active_flip = 1
		}
		mv.phase = 4; mv.age = 0; mv.cand_ok[0] = 0; mv.cand_tot[0] = 0
		return pred
	}
	if mv.phase == 3 {
		gw_lut6_observe(&mv.active.lut, x, y_pm1)
		mv.age += 1
		if mv.age >= 512 {
			gw_lut6_prune_irrelevant(&mv.active.lut)
			mv.phase = 0; mv.age = 0; mv.wsum = 0; mv.win = {}
		}
		return pred
	}
	if mv.phase == 4 {
		if gw_ps_eval_pm1(&mv.active, x) == y_pm1 { mv.cand_ok[0] += 1 } else { mv.cand_ok[0] -= 1 }
		mv.age += 1
		if mv.age >= 64 {
			mv.active_flip = 1 if mv.cand_ok[0] >= 0 else -1
			mv.phase = 0; mv.age = 0; mv.wsum = 0; mv.win = {}
		}
		return pred
	}

	if mode == 0 {
		if mv.age == 512 {
			mv.compute_cost += 24
			m1: [GW_D]i64
			for i in 0..<GW_D { m1[i] = i64(mv.bt12.m1[i]) }
			kh, _ := gw_infer_width_mf(&m1, k_all[:], 0)
			vv: [GW_D]i8
			mv.cands[0] = GW_PolySkill{kind = 1, k = 1}
			mv.cands[0].f[0] = gw_top_k_maj(&m1, kh, &vv)
			mv.cand_tried |= 1
			vars: [6]u8
			gw_lut6_propose_support(&mv.bt12, 6, &vars)
			gw_lut6_init_support(&mv.cand_lut, vars[:], 6)
			mv.lut_started = 1
		}
		if mv.age > 512 && mv.age <= 768 && (mv.cand_tried & 1) != 0 {
			mv.cand_tot[0] += 1
			if gw_ps_eval_pm1(&mv.cands[0], x) == y_pm1 { mv.cand_ok[0] += 1 }
			if mv.age == 768 {
				ag := mv.cand_ok[0] if mv.cand_ok[0] >= mv.cand_tot[0] - mv.cand_ok[0] else mv.cand_tot[0] - mv.cand_ok[0]
				if ag * 100 >= mv.cand_tot[0] * 94 {
					mv.active = mv.cands[0]
					mv.active_flip = 1 if mv.cand_ok[0] >= mv.cand_tot[0] - mv.cand_ok[0] else -1
					gw_mw_add_shelter(mv, &mv.active, mv.active_flip)
					mv.op_wins[0] += 1
					mv.phase = 0; mv.age = 0; mv.wsum = 0; mv.win = {}
					return pred
				}
			}
		}
		if mv.age == 1536 && mv.lut_started != 0 {
			gw_lut6_prune_irrelevant(&mv.cand_lut)
			mv.cands[1] = GW_PolySkill{kind = 2, lut = mv.cand_lut}
			mv.compute_cost += 64
			mv.cand_tried |= 2
		}
		if mv.age > 1536 && mv.age <= 1792 && (mv.cand_tried & 2) != 0 {
			mv.cand_tot[1] += 1
			if gw_ps_eval_pm1(&mv.cands[1], x) == y_pm1 { mv.cand_ok[1] += 1 }
			if mv.age == 1792 {
				if mv.cand_ok[1] * 100 >= mv.cand_tot[1] * 94 {
					mv.active = mv.cands[1]
					mv.active_flip = 1
					gw_mw_add_shelter(mv, &mv.active, 1)
					mv.op_wins[1] += 1
					mv.phase = 0; mv.age = 0; mv.wsum = 0; mv.win = {}
					return pred
				}
				mv.compute_cost += 32
				e20 := int(gw_bt12_top20_c2_energy(&mv.bt12))
				e_norm := (e20 * 512) / 1792
				sig := 1 if e_norm >= 1200 else 0
				jump_c3 := gw_smith_better(mv.mw_win[sig][1], mv.mw_tot[sig], 2024, mv.mw_win[sig][0], mv.mw_tot[sig], 276)
				if !jump_c3 {
					mv.compute_cost += 276
					pr := gw_discover_2xor(&mv.bt12, k_all[:], 0, 2, 16)
					if pr.valid {
						mv.cands[2] = GW_PolySkill{kind = 1, k = 2}
						mv.cands[2].f[0] = pr.a; mv.cands[2].f[1] = pr.b
						mv.cand_tried |= 4
					}
				}
				mv.lut_started = 2 + sig
			}
		}
		if mv.age > 1792 && mv.age <= 2048 && (mv.cand_tried & 4) != 0 {
			mv.cand_tot[2] += 1
			if gw_ps_eval_pm1(&mv.cands[2], x) == y_pm1 { mv.cand_ok[2] += 1 }
			if mv.age == 2048 {
				ag := mv.cand_ok[2] if mv.cand_ok[2] >= mv.cand_tot[2] - mv.cand_ok[2] else mv.cand_tot[2] - mv.cand_ok[2]
				if ag * 100 >= mv.cand_tot[2] * 94 {
					sig := mv.lut_started - 2 if mv.lut_started >= 2 else 0
					mv.mw_win[sig][0] += 1; mv.mw_tot[sig] += 1
					mv.active = mv.cands[2]
					mv.active_flip = 1 if mv.cand_ok[2] >= mv.cand_tot[2] - mv.cand_ok[2] else -1
					gw_mw_add_shelter(mv, &mv.active, mv.active_flip)
					mv.op_wins[2] += 1
					mv.phase = 0; mv.age = 0; mv.wsum = 0; mv.win = {}
					return pred
				}
				mv.bt3 = {}
			}
		}
		if mv.age == 1792 && (mv.cand_tried & 4) == 0 { mv.bt3 = {} }
		if mv.age > 2048 && mv.age <= 3328 {
			gw_bt3_add(&mv.bt3, x, y_pm1)
			if mv.age == 3328 {
				mv.compute_cost += 2024
				tr := gw_discover_3xor(&mv.bt3, k5[:], 0, 2, 16)
				if tr.valid {
					mv.cands[3] = GW_PolySkill{kind = 1, k = 3}
					mv.cands[3].f[0] = tr.a; mv.cands[3].f[1] = tr.b; mv.cands[3].f[2] = tr.c
					mv.cand_tried |= 8
				}
			}
		}
		if mv.age > 3328 && mv.age <= 3584 && (mv.cand_tried & 8) != 0 {
			mv.cand_tot[3] += 1
			if gw_ps_eval_pm1(&mv.cands[3], x) == y_pm1 { mv.cand_ok[3] += 1 }
			if mv.age == 3584 {
				ag := mv.cand_ok[3] if mv.cand_ok[3] >= mv.cand_tot[3] - mv.cand_ok[3] else mv.cand_tot[3] - mv.cand_ok[3]
				if ag * 100 >= mv.cand_tot[3] * 94 {
					sig := mv.lut_started - 2 if mv.lut_started >= 2 else 0
					mv.mw_win[sig][1] += 1; mv.mw_tot[sig] += 1
					mv.active = mv.cands[3]
					mv.active_flip = 1 if mv.cand_ok[3] >= mv.cand_tot[3] - mv.cand_ok[3] else -1
					gw_mw_add_shelter(mv, &mv.active, mv.active_flip)
					mv.op_wins[3] += 1
					mv.phase = 0; mv.age = 0; mv.wsum = 0; mv.win = {}
					return pred
				}
				mv.bt4 = {}
			}
		}
		if mv.age == 3584 && (mv.cand_tried & 8) == 0 { mv.bt4 = {} }
		if mv.age > 3584 && mv.age <= 5632 {
			gw_bt4_add(&mv.bt4, x, y_pm1)
			if mv.age == 5632 {
				mv.compute_cost += 10626
				qr := gw_discover_4xor(&mv.bt4, 3, false, 16)
				if qr.valid {
					mv.cands[4] = GW_PolySkill{kind = 1, k = 4, f = qr.f}
					mv.cand_tried |= 16
				}
			}
		}
		if mv.age > 5632 && mv.age <= 5888 {
			if (mv.cand_tried & 16) != 0 {
				mv.cand_tot[4] += 1
				if gw_ps_eval_pm1(&mv.cands[4], x) == y_pm1 { mv.cand_ok[4] += 1 }
			}
			if mv.age == 5888 {
				if (mv.cand_tried & 16) != 0 {
					ag := mv.cand_ok[4] if mv.cand_ok[4] >= mv.cand_tot[4] - mv.cand_ok[4] else mv.cand_tot[4] - mv.cand_ok[4]
					if ag * 100 >= mv.cand_tot[4] * 90 {
						sig := mv.lut_started - 2 if mv.lut_started >= 2 else 0
						mv.mw_win[sig][2] += 1; mv.mw_tot[sig] += 1
						mv.active = mv.cands[4]
						mv.active_flip = 1 if mv.cand_ok[4] >= mv.cand_tot[4] - mv.cand_ok[4] else -1
						gw_mw_add_shelter(mv, &mv.active, mv.active_flip)
						mv.op_wins[4] += 1
					}
				}
				mv.phase = 0; mv.age = 0; mv.wsum = 0; mv.win = {}
			}
		}
	}
	return pred
}
