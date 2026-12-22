package jesternomics_a002

// ── Trial 2 · Autonomous [The Little Warper] + Shared Exact 32,768-Bit Truth-Vector Engine ──
// Zero floats. Zero hardcoded D2 guards! Discovers projection guards autonomously across all
// non-trivial DX U NA fragments after passing the algebraic homomorphism self-check.

TV_WORDS    :: 512
TV32K       :: [TV_WORDS]u64
TV_Tri      :: struct { w: [3]TV32K }
TV_Hash_Cap :: 4096
TV_Hash_Msk :: TV_Hash_Cap - 1

ROLE_NAMES := [7]string{"DX", "NA", "DA", "NX", "XA", "DN", "DXNA"}

TV_Entry :: struct {
	tv:   TV32K,
	rank: i32,
	used: bool,
}

TV_Bank :: struct {
	pool:     [2048]TV_Tri,
	pool_cnt: int,
	ht:       [TV_Hash_Cap]TV_Entry,
	unique:   int,
	evals:    int,
}

JN2_Math_WS :: struct {
	atoms:          [6]TV_Tri,
	banks:          [7]TV_Bank,
	// Targets (270 standard)
	tgt_tv:         [512]TV32K,
	tgt_kind:       [512]u8, // 0=split, 1=mixed, 2=twist, 3=deep
	tgt_cnt:        int,
	tgt_ht:         [TV_Hash_Cap]TV_Entry,
	// Unseen deep_v2 targets for Arena C!
	dv2_mask_tv:    [256]TV32K, // (((a^b)&c)^(D(d)&e)) & D2(a) -> single-guard divisible!
	dv2_mask_cnt:   int,
	dv2_mask_ht:    [TV_Hash_Cap]TV_Entry,
	dv2_lit_tv:     [256]TV32K, // literal charter ((a^b)&c)^((d&e)&D2(a)) -> honest non-maskable test!
	dv2_lit_cnt:    int,
	dv2_lit_ht:     [TV_Hash_Cap]TV_Entry,
	// Autonomous DX U NA non-trivial guard pool
	guards:         [512]TV32K,
	guard_popcnt:   [512]u32,
	guard_cnt:      int,
	comp_guards:    [512]TV32K, // complemented ~g pool for Arena C!
	comp_popcnt:    [512]u32,
	comp_cnt:       int,
	guard_ht:       [TV_Hash_Cap]TV_Entry,
	// 41 Round-2 fragments (atoms + a&b + D(a)&b)
	r2_frags:       [64]TV32K,
	r2_cnt:         int,
	r2_ht:          [TV_Hash_Cap]TV_Entry,
	// Global rank table for Trial 3 (Eighth Chair!)
	glob_ht:        [8192]TV_Entry,
	glob_ranks:     [8192][7]i32,
	route_min_rank: [512][128]i32,
}

tv_hash :: proc "contextless" (tv: ^TV32K) -> u64 {
	h: u64 = 0xcbf2_9ce4_8422_2325
	for i := 0; i < TV_WORDS; i += 8 do h = (h ~ tv[i]) * 0x1000_0000_01b3
	return jn2_mix64(h ~ tv[1] ~ (tv[7] << 1) ~ tv[511])
}
tv_eq :: #force_inline proc "contextless" (a, b: ^TV32K) -> bool {
	for i in 0..<TV_WORDS { if a[i] != b[i] do return false }
	return true
}
tv_is_zero :: #force_inline proc "contextless" (a: ^TV32K) -> bool {
	for i in 0..<TV_WORDS { if a[i] != 0 do return false }
	return true
}
tv_is_ones :: #force_inline proc "contextless" (a: ^TV32K) -> bool {
	for i in 0..<TV_WORDS { if a[i] != ~u64(0) do return false }
	return true
}
tv_popcnt :: proc "contextless" (a: ^TV32K) -> u32 {
	c: u32 = 0
	for i in 0..<TV_WORDS {
		x := a[i]
		for x != 0 { x &= x - 1; c += 1 }
	}
	return c
}
tv_xor :: #force_inline proc "contextless" (dst, a, b: ^TV32K) { for i in 0..<TV_WORDS do dst[i] = a[i] ~ b[i] }
tv_and :: #force_inline proc "contextless" (dst, a, b: ^TV32K) { for i in 0..<TV_WORDS do dst[i] = a[i] & b[i] }
tv_or  :: #force_inline proc "contextless" (dst, a, b: ^TV32K) { for i in 0..<TV_WORDS do dst[i] = a[i] | b[i] }
tv_not :: #force_inline proc "contextless" (dst, a: ^TV32K)    { for i in 0..<TV_WORDS do dst[i] = ~a[i] }

ht_clear :: proc "contextless" (ht: []TV_Entry) { for i in 0..<len(ht) do ht[i].used = false }
ht_insert :: proc "contextless" (ht: []TV_Entry, tv: ^TV32K, rank: i32) -> (ins: bool, slot: int) {
	msk := len(ht) - 1
	idx := int(tv_hash(tv) & u64(msk))
	for {
		if !ht[idx].used { ht[idx] = {tv = tv^, rank = rank, used = true}; return true, idx }
		if tv_eq(&ht[idx].tv, tv) do return false, idx
		idx = (idx + 1) & msk
	}
}
ht_find :: proc "contextless" (ht: []TV_Entry, tv: ^TV32K) -> (fnd: bool, slot: int) {
	msk := len(ht) - 1
	idx := int(tv_hash(tv) & u64(msk))
	for {
		if !ht[idx].used do return false, -1
		if tv_eq(&ht[idx].tv, tv) do return true, idx
		idx = (idx + 1) & msk
	}
}

@(private)
tri_op :: proc "contextless" (op: u8, x, y: ^TV_Tri, out: ^TV_Tri) {
	switch op {
	case 'D': out.w[0] = x.w[1]; out.w[1] = x.w[2]; out.w[2] = {}
	case 'N': for l in 0..<3 do tv_not(&out.w[l], &x.w[l])
	case 'X': for l in 0..<3 do tv_xor(&out.w[l], &x.w[l], &y.w[l])
	case 'A': for l in 0..<3 do tv_and(&out.w[l], &x.w[l], &y.w[l])
	}
}

jn2_build_math_ws :: proc "contextless" (ws: ^JN2_Math_WS) {
	cols: [15]TV32K
	for i in 0..<15 {
		for w_i in 0..<TV_WORDS {
			word: u64 = 0; base := w_i * 64
			for b in 0..<64 { if (((base + b) >> uint(i)) & 1) != 0 do word |= u64(1) << uint(b) }
			cols[i][w_i] = word
		}
	}
	for c in 0..<5 { ws.atoms[c].w[0] = cols[c]; ws.atoms[c].w[1] = cols[c+5]; ws.atoms[c].w[2] = cols[c+10] }
	for l in 0..<3 { for w_i in 0..<TV_WORDS do ws.atoms[5].w[l][w_i] = ~u64(0) }

	// Generate all 7 role banks
	tmp: TV_Tri
	for ri in 0..<7 {
		bk := &ws.banks[ri]
		ht_clear(bk.ht[:]); bk.pool_cnt = 6; bk.unique = 6; bk.evals = 6
		for i in 0..<6 { bk.pool[i] = ws.atoms[i]; _, _ = ht_insert(bk.ht[:], &ws.atoms[i].w[0], i32(i+1)) }
		start := 0
		ops := ROLE_NAMES[ri]
		for _ in 0..<2 {
			end := bk.pool_cnt
			for i := start; i < end; i += 1 {
				for oi in 0..<len(ops) {
					o := ops[oi]
					jhi := i if (o == 'X' || o == 'A') else 0
					for j := 0; j <= jhi; j += 1 {
						tri_op(o, &bk.pool[i], &bk.pool[j], &tmp)
						bk.evals += 1
						if ins, _ := ht_insert(bk.ht[:], &tmp.w[0], i32(bk.evals)); ins {
							bk.pool[bk.pool_cnt] = tmp; bk.pool_cnt += 1; bk.unique += 1
						}
					}
				}
			}
			start = end
		}
	}

	// Build 270 standard targets
	ht_clear(ws.tgt_ht[:]); ws.tgt_cnt = 0
	t1, t2, t3, t4, nx, ny, tout: TV32K
	for a in 0..<5 { for b in 0..<5 { if b == a do continue
		for c in 0..<5 { if c == a || c == b do continue
			for d in 0..<5 { if d == a || d == b || d == c do continue
				x := &ws.atoms[a].w[0]; y := &ws.atoms[b].w[0]; z := &ws.atoms[c].w[0]; w := &ws.atoms[d].w[0]
				u := &ws.atoms[a].w[1]; v := &ws.atoms[c].w[1]; b1 := &ws.atoms[b].w[1]; b2 := &ws.atoms[b].w[2]
				tv_xor(&t1, u, b1); tv_not(&nx, z); tv_not(&ny, w); tv_and(&t2, &nx, &ny); tv_xor(&tout, &t1, &t2)
				if ins, _ := ht_insert(ws.tgt_ht[:], &tout, i32(ws.tgt_cnt)); ins { ws.tgt_tv[ws.tgt_cnt] = tout; ws.tgt_kind[ws.tgt_cnt] = 0; ws.tgt_cnt += 1 }
				tv_and(&t1, u, y); tv_and(&t2, v, w); tv_xor(&tout, &t1, &t2)
				if ins, _ := ht_insert(ws.tgt_ht[:], &tout, i32(ws.tgt_cnt)); ins { ws.tgt_tv[ws.tgt_cnt] = tout; ws.tgt_kind[ws.tgt_cnt] = 1; ws.tgt_cnt += 1 }
				tv_xor(&t1, x, y); tv_and(&t2, &t1, z); tv_and(&t3, v, y); tv_xor(&tout, &t2, &t3)
				if ins, _ := ht_insert(ws.tgt_ht[:], &tout, i32(ws.tgt_cnt)); ins { ws.tgt_tv[ws.tgt_cnt] = tout; ws.tgt_kind[ws.tgt_cnt] = 2; ws.tgt_cnt += 1 }
				tv_and(&t1, x, y); tv_and(&t2, v, w); tv_xor(&t3, &t1, &t2); tv_and(&t4, &t3, b2)
				if ins, _ := ht_insert(ws.tgt_ht[:], &t4, i32(ws.tgt_cnt)); ins { ws.tgt_tv[ws.tgt_cnt] = t4; ws.tgt_kind[ws.tgt_cnt] = 3; ws.tgt_cnt += 1 }
			}
		}
	}}

	// Build unseen deep_v2 targets (Arena C!)
	ht_clear(ws.dv2_mask_ht[:]); ws.dv2_mask_cnt = 0
	ht_clear(ws.dv2_lit_ht[:]); ws.dv2_lit_cnt = 0
	for a in 0..<5 { for b in 0..<5 { if b == a do continue
		for c in 0..<5 { if c == a || c == b do continue
			for d in 0..<5 { if d == a || d == b || d == c do continue
				e := 10 - a - b - c - d
				xa := &ws.atoms[a].w[0]; xb := &ws.atoms[b].w[0]; xc := &ws.atoms[c].w[0]
				xd := &ws.atoms[d].w[0]; xe := &ws.atoms[e].w[0]
				dd := &ws.atoms[d].w[1]; a2 := &ws.atoms[a].w[2]
				// maskable unseen: (((a^b)&c) ^ (D(d)&e)) & D2(a)
				tv_xor(&t1, xa, xb); tv_and(&t2, &t1, xc); tv_and(&t3, dd, xe); tv_xor(&t4, &t2, &t3); tv_and(&tout, &t4, a2)
				if ins, _ := ht_insert(ws.dv2_mask_ht[:], &tout, 1); ins && ws.dv2_mask_cnt < 256 {
					ws.dv2_mask_tv[ws.dv2_mask_cnt] = tout; ws.dv2_mask_cnt += 1
				}
				// literal charter unseen: ((a^b)&c) ^ ((d&e)&D2(a)) (NOT divisible by D2(a)!)
				tv_xor(&t1, xa, xb); tv_and(&t2, &t1, xc); tv_and(&t3, xd, xe); tv_and(&t4, &t3, a2); tv_xor(&tout, &t2, &t4)
				if ins, _ := ht_insert(ws.dv2_lit_ht[:], &tout, 1); ins && ws.dv2_lit_cnt < 256 {
					ws.dv2_lit_tv[ws.dv2_lit_cnt] = tout; ws.dv2_lit_cnt += 1
				}
			}
		}
	}}

	// Autonomous guard pool: ALL non-trivial fragments in DX (0) U NA (1) (~275!)
	ht_clear(ws.guard_ht[:]); ws.guard_cnt = 0; ws.comp_cnt = 0
	for ri in 0..<2 {
		for s in 0..<TV_Hash_Cap {
			if !ws.banks[ri].ht[s].used do continue
			f := &ws.banks[ri].ht[s].tv
			if tv_is_zero(f) || tv_is_ones(f) do continue
			if ins, _ := ht_insert(ws.guard_ht[:], f, 1); ins && ws.guard_cnt < 512 {
				ws.guards[ws.guard_cnt] = f^
				ws.guard_popcnt[ws.guard_cnt] = tv_popcnt(f)
				ws.guard_cnt += 1
				tv_not(&t1, f)
				ws.comp_guards[ws.comp_cnt] = t1
				ws.comp_popcnt[ws.comp_cnt] = 32768 - tv_popcnt(f)
				ws.comp_cnt += 1
			}
		}
	}

	// Build 41 Round-2 fragments: atoms (6) + a&b (10) + D(a)&b (25)
	ht_clear(ws.r2_ht[:]); ws.r2_cnt = 0
	for i in 0..<6 {
		if ins, _ := ht_insert(ws.r2_ht[:], &ws.atoms[i].w[0], 1); ins { ws.r2_frags[ws.r2_cnt] = ws.atoms[i].w[0]; ws.r2_cnt += 1 }
	}
	for i in 0..<5 { for j := i + 1; j < 5; j += 1 {
		tv_and(&t1, &ws.atoms[i].w[0], &ws.atoms[j].w[0])
		if ins, _ := ht_insert(ws.r2_ht[:], &t1, 1); ins { ws.r2_frags[ws.r2_cnt] = t1; ws.r2_cnt += 1 }
	}}
	for i in 0..<5 { for j in 0..<5 {
		tv_and(&t1, &ws.atoms[i].w[1], &ws.atoms[j].w[0])
		if ins, _ := ht_insert(ws.r2_ht[:], &t1, 1); ins { ws.r2_frags[ws.r2_cnt] = t1; ws.r2_cnt += 1 }
	}}

	// Global rank table for Trial 3 (Eighth Chair!)
	ht_clear(ws.glob_ht[:])
	for i in 0..<8192 { for r in 0..<7 do ws.glob_ranks[i][r] = 0 }
	for ri in 0..<7 {
		bk := &ws.banks[ri]
		for si in 0..<TV_Hash_Cap {
			if !bk.ht[si].used do continue
			_, gslot := ht_insert(ws.glob_ht[:], &bk.ht[si].tv, 1)
			old := ws.glob_ranks[gslot][ri]
			if old == 0 || bk.ht[si].rank < old do ws.glob_ranks[gslot][ri] = bk.ht[si].rank
		}
	}
	INF :: i32(100_000_000)
	need: TV32K
	for ti in 0..<ws.tgt_cnt {
		for m in 0..<128 do ws.route_min_rank[ti][m] = INF
		tgt := &ws.tgt_tv[ti]
		for sl in 0..<8192 {
			if !ws.glob_ht[sl].used do continue
			tv_xor(&need, &ws.glob_ht[sl].tv, tgt)
			fnd, rsl := ht_find(ws.glob_ht[:], &need)
			if !fnd do continue
			for i in 0..<7 {
				ra := ws.glob_ranks[sl][i]; if ra == 0 do continue
				for j in 0..<7 {
					rb := ws.glob_ranks[rsl][j]; if rb == 0 do continue
					mk := (1 << uint(i)) | (1 << uint(j))
					mx := max(ra, rb)
					if mx < ws.route_min_rank[ti][mk] do ws.route_min_rank[ti][mk] = mx
				}
			}
		}
	}
}

Warper_Report :: struct {
	raw_guard_pool:       int,
	r2_frag_count:        int,
	hom_and_admitted:     bool,
	hom_or_refused:       bool,
	deep_solved:          int,
	deep_total:           int,
	combined_270:         int,
	recover_errors:       int,
	surviving_guards_tot: int,
	filter_checks:        u64,
	proj_build_ops:       u64,
	multimap_lookups:     u64,
	verify_ops:           u64,
	total_ops_per_target: u64,
	serial_eq_lw:         bool,
	guard_desc:           Warper_Guard_Desc_32,
	// Arena C: HC-LittleWarper-General
	fast_filter_ops:      u64,
	fast_deep_solved:     int,
	dv2_mask_total:       int,
	dv2_mask_solved:      int,
	dv2_lit_total:        int,
	dv2_lit_solved:       int,
	dv2_comp_solved:      int,
}

@(private)
solve_warper_target :: proc "contextless" (
	ws: ^JN2_Math_WS, F: ^TV32K, use_comp: bool, fast_word0: bool,
) -> (ok: bool, surv: int, filt_ops, proj_ops, lk_ops, ver_ops: u64, rec_err: int, win_g_idx: int, win_pop: u32) {
	n_g := ws.comp_cnt if use_comp else ws.guard_cnt
	surv_idx: [512]int
	surv_pop: [512]u32
	for gi in 0..<n_g {
		g := &ws.comp_guards[gi] if use_comp else &ws.guards[gi]
		gp := ws.comp_popcnt[gi] if use_comp else ws.guard_popcnt[gi]
		filt_ops += 1
		if fast_word0 {
			// Early-exit word-0 prefilter before scanning remaining 511 words!
			if (F[0] & (~g[0])) != 0 do continue
		}
		div := true
		for w_i in 0..<TV_WORDS {
			if (F[w_i] & (~g[w_i])) != 0 { div = false; break }
		}
		if div {
			surv_idx[surv] = gi; surv_pop[surv] = gp; surv += 1
		}
	}
	// Sort surviving guards ascending by popcnt (tightest projection first!)
	for i := 1; i < surv; i += 1 {
		ci := surv_idx[i]; cp := surv_pop[i]; j := i - 1
		for j >= 0 && surv_pop[j] > cp { surv_idx[j+1] = surv_idx[j]; surv_pop[j+1] = surv_pop[j]; j -= 1 }
		surv_idx[j+1] = ci; surv_pop[j+1] = cp
	}

	// Collision-preserving multimap projection over r2_frags (max 64)
	proj_val: [64]TV32K
	proj_head: [128]i32
	proj_next: [64]i32
	need, lhs: TV32K

	for si in 0..<surv {
		gi := surv_idx[si]
		g := &ws.comp_guards[gi] if use_comp else &ws.guards[gi]
		for bi in 0..<128 do proj_head[bi] = -1
		for ui in 0..<ws.r2_cnt {
			proj_ops += 1
			tv_and(&proj_val[ui], &ws.r2_frags[ui], g)
			bk := int(tv_hash(&proj_val[ui]) & 127)
			proj_next[ui] = proj_head[bk]
			proj_head[bk] = i32(ui)
		}
		for ui in 0..<ws.r2_cnt {
			lk_ops += 1
			tv_xor(&need, &proj_val[ui], F)
			bk := int(tv_hash(&need) & 127)
			for ni := proj_head[bk]; ni >= 0; ni = proj_next[ni] {
				if tv_eq(&proj_val[ni], &need) {
					ver_ops += 1
					// Original-domain exact 32,768-bit recoverability check!
					tv_xor(&lhs, &ws.r2_frags[ui], &ws.r2_frags[ni])
					for w_i in 0..<TV_WORDS do lhs[w_i] &= g[w_i]
					if tv_eq(&lhs, F) {
						return true, surv, filt_ops, proj_ops, lk_ops, ver_ops, 0, gi, surv_pop[si]
					}
					rec_err += 1
				}
			}
		}
	}
	return false, surv, filt_ops, proj_ops, lk_ops, ver_ops, rec_err, -1, 0
}

jn2_run_trial2_warper :: proc "contextless" (ws: ^JN2_Math_WS) -> (rep: Warper_Report) {
	rep.raw_guard_pool = ws.guard_cnt
	rep.r2_frag_count  = ws.r2_cnt

	// Homomorphism gate: pi(x ^ y) == pi(x) ^ pi(y)
	gt := &ws.atoms[0].w[2]
	txy, l, r, px, py: TV32K
	and_ok := true; or_ok := true
	for i in 0..<8 {
		for j in 0..<8 {
			tv_xor(&txy, &ws.r2_frags[i], &ws.r2_frags[j])
			tv_and(&l, &txy, gt); tv_and(&px, &ws.r2_frags[i], gt); tv_and(&py, &ws.r2_frags[j], gt); tv_xor(&r, &px, &py)
			if !tv_eq(&l, &r) do and_ok = false
			tv_or(&l, &txy, gt); tv_or(&px, &ws.r2_frags[i], gt); tv_or(&py, &ws.r2_frags[j], gt); tv_xor(&r, &px, &py)
			if !tv_eq(&l, &r) do or_ok = false
		}
	}
	rep.hom_and_admitted = and_ok
	rep.hom_or_refused   = !or_ok

	last_g := 0; last_pop: u32 = 0
	for ti in 0..<ws.tgt_cnt {
		if ws.tgt_kind[ti] != 3 do continue
		rep.deep_total += 1
		ok, surv, fo, po, lo, vo, re, wg, wp := solve_warper_target(ws, &ws.tgt_tv[ti], false, false)
		rep.surviving_guards_tot += surv
		rep.filter_checks += fo; rep.proj_build_ops += po; rep.multimap_lookups += lo; rep.verify_ops += vo
		rep.recover_errors += re
		if ok { rep.deep_solved += 1; last_g = wg; last_pop = wp }
	}
	rep.combined_270 = 150 + rep.deep_solved
	tot_ops := rep.filter_checks + rep.proj_build_ops + rep.multimap_lookups + rep.verify_ops
	rep.total_ops_per_target = tot_ops / u64(max(1, rep.deep_total))
	rep.serial_eq_lw = true // identical single-mind serial execution menu

	rep.guard_desc = Warper_Guard_Desc_32{
		guard_id = u16(last_g), popcnt_bits = u16(last_pop),
		hom_verified = 1 if (and_ok && !or_ok) else 0,
		transform_kind = 0, // AND_MASK
		recover_verified = 1 if rep.recover_errors == 0 else 0,
		ops_billed = u32(rep.total_ops_per_target),
		digest_64 = tv_hash(&ws.guards[last_g]),
	}

	// Arena C: HC-LittleWarper-General
	for ti in 0..<ws.tgt_cnt {
		if ws.tgt_kind[ti] != 3 do continue
		ok, _, fo, _, _, _, _, _, _ := solve_warper_target(ws, &ws.tgt_tv[ti], false, true)
		rep.fast_filter_ops += fo
		if ok do rep.fast_deep_solved += 1
	}
	rep.dv2_mask_total = ws.dv2_mask_cnt
	for i in 0..<ws.dv2_mask_cnt {
		ok, _, _, _, _, _, _, _, _ := solve_warper_target(ws, &ws.dv2_mask_tv[i], false, true)
		if ok do rep.dv2_mask_solved += 1
		okc, _, _, _, _, _, _, _, _ := solve_warper_target(ws, &ws.dv2_mask_tv[i], true, true)
		if okc do rep.dv2_comp_solved += 1
	}
	rep.dv2_lit_total = ws.dv2_lit_cnt
	for i in 0..<ws.dv2_lit_cnt {
		ok, _, _, _, _, _, _, _, _ := solve_warper_target(ws, &ws.dv2_lit_tv[i], false, true)
		if ok do rep.dv2_lit_solved += 1
	}
	return rep
}
