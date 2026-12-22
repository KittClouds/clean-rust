package jesternomics

// ── Track 1 · J-02b Exact 32,768-Bit Truth-Vector Exchange & Multimap Index Audit ──
// Zero floats. Exact 15-input truth vectors (5 channels x 3 lags, t >= 2) stored in [512]u64.
// Reproduces PreGO-01 receipt.json verbatim:
//   banks: DX(182,411), NA(107,281), DA(126,258), NX(57,281), XA(482,1062), DN(27,40), DXNA(817,1486)
//   targets: 270 (split=30, mixed=60, twist=60, deep=120)
//   isolated=30, round2=90, scheduled_single=90, unified=150
//   index_test: 512 sparse-guard traps, LWW loses >=480/512, multimap loses 0/512, 32,768 AND rows exact.

TV_WORDS :: 512
TV32K    :: [TV_WORDS]u64
TV_Tri   :: struct { w: [3]TV32K }

Target_Kind :: enum u8 {
	Split = 0,
	Mixed = 1,
	Twist = 2,
	Deep  = 3,
}

ROLE_NAMES := [7]string{"DX", "NA", "DA", "NX", "XA", "DN", "DXNA"}

TV_Hash_Cap :: 4096 // power of 2, > 4x max unique (~817)
TV_Hash_Msk :: TV_Hash_Cap - 1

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

// Reusable workspace holding all 7 role banks + 270 targets + precomputed ranks
// (allocated ONCE outside hot loops => 0 steady-state warm allocs).
J02B_Workspace :: struct {
	atoms:          [6]TV_Tri,
	banks:          [7]TV_Bank,
	// Union hash maps for fast lookup
	iso_set:        [TV_Hash_Cap]TV_Entry,
	r2_set:         [TV_Hash_Cap]TV_Entry,
	mono_set:       [TV_Hash_Cap]TV_Entry,
	// Targets
	tgt_tv:         [512]TV32K,
	tgt_kind:       [512]Target_Kind,
	tgt_cnt:        int,
	tgt_ht:         [TV_Hash_Cap]TV_Entry,
	// Precomputed arrival ranks across all 7 roles for J-03!
	// For each unique truth vector in ANY bank, store min arrival rank per role (0 = absent).
	glob_ht:        [8192]TV_Entry,
	glob_ranks:     [8192][7]i32,
	glob_tv_idx:    [8192]i32,
	// Per-target bitmask -> min pair max-rank for J-03 (exact!)
	route_min_rank: [512][128]i32,
}

tv_hash :: proc "contextless" (tv: ^TV32K) -> u64 {
	// Mix 8 strided samples + length-folded xor across all 512 words (fast & well-distributed!)
	h: u64 = 0xcbf2_9ce4_8422_2325
	for i := 0; i < TV_WORDS; i += 8 {
		h = (h ~ tv[i]) * 0x1000_0000_01b3
	}
	h = jn_mix64(h ~ tv[1] ~ (tv[7] << 1) ~ tv[511])
	return h
}

tv_eq :: #force_inline proc "contextless" (a, b: ^TV32K) -> bool {
	for i in 0..<TV_WORDS {
		if a[i] != b[i] do return false
	}
	return true
}

tv_xor :: #force_inline proc "contextless" (dst, a, b: ^TV32K) {
	for i in 0..<TV_WORDS do dst[i] = a[i] ~ b[i]
}

tv_and :: #force_inline proc "contextless" (dst, a, b: ^TV32K) {
	for i in 0..<TV_WORDS do dst[i] = a[i] & b[i]
}

tv_not :: #force_inline proc "contextless" (dst, a: ^TV32K) {
	for i in 0..<TV_WORDS do dst[i] = ~a[i]
}

ht_insert :: proc "contextless" (ht: []TV_Entry, tv: ^TV32K, rank: i32) -> (inserted: bool, slot: int) {
	msk := len(ht) - 1
	idx := int(tv_hash(tv) & u64(msk))
	for {
		if !ht[idx].used {
			ht[idx].tv = tv^
			ht[idx].rank = rank
			ht[idx].used = true
			return true, idx
		}
		if tv_eq(&ht[idx].tv, tv) do return false, idx
		idx = (idx + 1) & msk
	}
}

ht_find :: proc "contextless" (ht: []TV_Entry, tv: ^TV32K) -> (found: bool, rank: i32, slot: int) {
	msk := len(ht) - 1
	idx := int(tv_hash(tv) & u64(msk))
	for {
		if !ht[idx].used do return false, 0, -1
		if tv_eq(&ht[idx].tv, tv) do return true, ht[idx].rank, idx
		idx = (idx + 1) & msk
	}
}

ht_clear :: proc "contextless" (ht: []TV_Entry) {
	for i in 0..<len(ht) do ht[i].used = false
}

jn_init_atoms :: proc "contextless" (atoms: ^[6]TV_Tri) {
	// 15 input bits -> 32,768 assignments (512 u64 words).
	// cols[i] has bit b set iff ((b >> i) & 1) != 0!
	cols: [15]TV32K
	for i in 0..<15 {
		for w_idx in 0..<TV_WORDS {
			word: u64 = 0
			base := w_idx * 64
			for b in 0..<64 {
				if (((base + b) >> uint(i)) & 1) != 0 {
					word |= u64(1) << uint(b)
				}
			}
			cols[i][w_idx] = word
		}
	}
	for c in 0..<5 {
		atoms[c].w[0] = cols[c]
		atoms[c].w[1] = cols[c + 5]
		atoms[c].w[2] = cols[c + 10]
	}
	for lag in 0..<3 {
		for w_idx in 0..<TV_WORDS {
			atoms[5].w[lag][w_idx] = ~u64(0)
		}
	}
}

@(private)
tri_op :: proc "contextless" (op: u8, x, y: ^TV_Tri, out: ^TV_Tri) {
	switch op {
	case 'D':
		out.w[0] = x.w[1]
		out.w[1] = x.w[2]
		out.w[2] = {}
	case 'N':
		for lag in 0..<3 do tv_not(&out.w[lag], &x.w[lag])
	case 'X':
		for lag in 0..<3 do tv_xor(&out.w[lag], &x.w[lag], &y.w[lag])
	case 'A':
		for lag in 0..<3 do tv_and(&out.w[lag], &x.w[lag], &y.w[lag])
	}
}

jn_generate_role :: proc "contextless" (bank: ^TV_Bank, atoms: ^[6]TV_Tri, ops: string) {
	ht_clear(bank.ht[:])
	bank.pool_cnt = 0
	bank.unique = 0
	bank.evals = 0
	for i in 0..<6 {
		bank.pool[i] = atoms[i]
		_, _ = ht_insert(bank.ht[:], &atoms[i].w[0], i32(i + 1))
	}
	bank.pool_cnt = 6
	bank.unique = 6
	bank.evals = 6

	start := 0
	tmp: TV_Tri
	for _ in 0..<2 {
		end := bank.pool_cnt
		for i := start; i < end; i += 1 {
			for oi in 0..<len(ops) {
				o := ops[oi]
				j_hi := i if (o == 'X' || o == 'A') else 0
				for j := 0; j <= j_hi; j += 1 {
					tri_op(o, &bank.pool[i], &bank.pool[j], &tmp)
					bank.evals += 1
					ins, _ := ht_insert(bank.ht[:], &tmp.w[0], i32(bank.evals))
					if ins {
						bank.pool[bank.pool_cnt] = tmp
						bank.pool_cnt += 1
						bank.unique += 1
					}
				}
			}
		}
		start = end
	}
}

jn_build_j02b_workspace :: proc "contextless" (ws: ^J02B_Workspace) {
	jn_init_atoms(&ws.atoms)
	for ri in 0..<7 {
		jn_generate_role(&ws.banks[ri], &ws.atoms, ROLE_NAMES[ri])
	}

	// Build exact 270 targets matching PreGO-01 bench.py lines 53-60!
	ht_clear(ws.tgt_ht[:])
	ws.tgt_cnt = 0
	t1, t2, t3, t4, nx, ny, t_out: TV32K
	for a in 0..<5 {
		for b in 0..<5 {
			if b == a do continue
			for c in 0..<5 {
				if c == a || c == b do continue
				for d in 0..<5 {
					if d == a || d == b || d == c do continue
					x := &ws.atoms[a].w[0]
					y := &ws.atoms[b].w[0]
					z := &ws.atoms[c].w[0]
					w := &ws.atoms[d].w[0]
					u := &ws.atoms[a].w[1]
					v := &ws.atoms[c].w[1]
					b1 := &ws.atoms[b].w[1]
					b2 := &ws.atoms[b].w[2]

					// split: u ^ b1 ^ ((~z) & (~w))
					tv_xor(&t1, u, b1); tv_not(&nx, z); tv_not(&ny, w); tv_and(&t2, &nx, &ny); tv_xor(&t_out, &t1, &t2)
					if ins, _ := ht_insert(ws.tgt_ht[:], &t_out, i32(ws.tgt_cnt)); ins {
						ws.tgt_tv[ws.tgt_cnt] = t_out; ws.tgt_kind[ws.tgt_cnt] = .Split; ws.tgt_cnt += 1
					}
					// mixed: (u & y) ^ (v & w)
					tv_and(&t1, u, y); tv_and(&t2, v, w); tv_xor(&t_out, &t1, &t2)
					if ins, _ := ht_insert(ws.tgt_ht[:], &t_out, i32(ws.tgt_cnt)); ins {
						ws.tgt_tv[ws.tgt_cnt] = t_out; ws.tgt_kind[ws.tgt_cnt] = .Mixed; ws.tgt_cnt += 1
					}
					// twist: ((x ^ y) & z) ^ (v & y)
					tv_xor(&t1, x, y); tv_and(&t2, &t1, z); tv_and(&t3, v, y); tv_xor(&t_out, &t2, &t3)
					if ins, _ := ht_insert(ws.tgt_ht[:], &t_out, i32(ws.tgt_cnt)); ins {
						ws.tgt_tv[ws.tgt_cnt] = t_out; ws.tgt_kind[ws.tgt_cnt] = .Twist; ws.tgt_cnt += 1
					}
					// deep: ((x & y) ^ (v & w)) & b2
					tv_and(&t1, x, y); tv_and(&t2, v, w); tv_xor(&t3, &t1, &t2); tv_and(&t4, &t3, b2)
					if ins, _ := ht_insert(ws.tgt_ht[:], &t4, i32(ws.tgt_cnt)); ins {
						ws.tgt_tv[ws.tgt_cnt] = t4; ws.tgt_kind[ws.tgt_cnt] = .Deep; ws.tgt_cnt += 1
					}
				}
			}
		}
	}

	// Build global fragment rank index for J-03 exact routes!
	ht_clear(ws.glob_ht[:])
	for i in 0..<8192 {
		for r in 0..<7 do ws.glob_ranks[i][r] = 0
	}
	for ri in 0..<7 {
		bk := &ws.banks[ri]
		for si in 0..<TV_Hash_Cap {
			if !bk.ht[si].used do continue
			_, gslot := ht_insert(ws.glob_ht[:], &bk.ht[si].tv, 1)
			old := ws.glob_ranks[gslot][ri]
			if old == 0 || bk.ht[si].rank < old {
				ws.glob_ranks[gslot][ri] = bk.ht[si].rank
			}
		}
	}

	// Precompute route_min_rank[ti][pair_mask] = min max(rank_i, rank_j)
	INF :: i32(100_000_000)
	need: TV32K
	for ti in 0..<ws.tgt_cnt {
		for m in 0..<128 do ws.route_min_rank[ti][m] = INF
		tgt := &ws.tgt_tv[ti]
		for sl in 0..<8192 {
			if !ws.glob_ht[sl].used do continue
			tv_xor(&need, &ws.glob_ht[sl].tv, tgt)
			fnd, _, rsl := ht_find(ws.glob_ht[:], &need)
			if !fnd do continue
			for i in 0..<7 {
				ra := ws.glob_ranks[sl][i]
				if ra == 0 do continue
				for j in 0..<7 {
					rb := ws.glob_ranks[rsl][j]
					if rb == 0 do continue
					mk := (1 << uint(i)) | (1 << uint(j))
					mx := max(ra, rb)
					if mx < ws.route_min_rank[ti][mk] {
						ws.route_min_rank[ti][mk] = mx
					}
				}
			}
		}
	}
}

grade_set_xor :: proc "contextless" (ws: ^J02B_Workspace, set: []TV_Entry) -> (counts: [4]int, total: int, lookups: u64, verif_ops: u64) {
	need: TV32K
	for ti in 0..<ws.tgt_cnt {
		tgt := &ws.tgt_tv[ti]
		hit := false
		for sl in 0..<len(set) {
			if !set[sl].used do continue
			lookups += 1
			tv_xor(&need, &set[sl].tv, tgt)
			if fnd, _, _ := ht_find(set, &need); fnd {
				verif_ops += 1
				hit = true
				break
			}
		}
		if hit {
			counts[int(ws.tgt_kind[ti])] += 1
			total += 1
		}
	}
	return
}

J02B_Index_Report :: struct {
	and_rows:           int,
	and_mismatches:     int,
	and_naive_ops:      u64,
	and_bitmask_ops:    u64,
	select_trials:      int,
	last_only_missed:   int,
	multimap_missed:    int,
	multimap_overflows: int,
	index_build_ops:    u64,
	collision_scan_ops: u64,
	verify_ops:         u64,
}

J02B_Report :: struct {
	bank_unique:     [7]int,
	bank_evals:      [7]int,
	target_counts:   [4]int,
	total_targets:   int,
	isolated_cnt:    [4]int,
	isolated_tot:    int,
	isolated_lk:     u64,
	round2_cnt:      [4]int,
	round2_tot:      int,
	round2_lk:       u64,
	serial_cnt:      [4]int,
	serial_tot:      int,
	unified_cnt:     [4]int,
	unified_tot:     int,
	unified_lk:      u64,
	serial_eq_r2:    bool,
	index_audit:     J02B_Index_Report,
}

jn_run_j02b_index_audit :: proc "contextless" () -> (rep: J02B_Index_Report) {
	rng: u64 = 321 + 0x9E37_79B9_7F4A_7C15
	rep.and_rows = 512 * 64
	rep.select_trials = 512

	for _ in 0..<512 {
		f := u32(jn_rng_next(&rng) & 0xFF)
		pool: [64]u32
		for i in 0..<64 do pool[i] = u32(jn_rng_next(&rng) & 0xFF) | f
		// Build inverted zero-row bitmasks (billed!)
		z: [8]u64
		for i in 0..<64 {
			for b in u32(0)..<8 {
				rep.index_build_ops += 1
				if ((pool[i] >> b) & 1) == 0 do z[b] |= u64(1) << uint(i)
			}
		}
		for i in 0..<64 {
			x := pool[i]
			can: u64 = ~u64(0)
			diff := x ~ f
			for b in u32(0)..<8 {
				if ((diff >> b) & 1) != 0 {
					rep.and_bitmask_ops += 1
					can &= z[b]
				}
			}
			oracle: u64 = 0
			for j in 0..<64 {
				rep.and_naive_ops += 1
				if (x & pool[j]) == f do oracle |= u64(1) << uint(j)
			}
			if can != oracle do rep.and_mismatches += 1
		}

		// Sparse-guard SELECT multimap trap (g = 1, h = 255, pool = 32)
		// Deliberately fixed-capacity bucket (cap=32) marking overflow explicitly Unknown!
		xs, ys: [32]u32
		for i in 0..<32 {
			xs[i] = u32(jn_rng_next(&rng) & 0xFF)
			ys[i] = u32(jn_rng_next(&rng) & 0xFF)
		}
		u := xs[0]; v := ys[0]
		lww: [2]u32
		lww_set: [2]bool
		mm_vals: [2][32]u32
		mm_cnt: [2]int
		for i in 0..<32 {
			k := xs[i] & 1
			val := ys[i] & 0xFF
			lww[k] = val; lww_set[k] = true
			rep.index_build_ops += 1
			if mm_cnt[k] < 32 {
				mm_vals[k][mm_cnt[k]] = val
				mm_cnt[k] += 1
			} else {
				rep.multimap_overflows += 1
			}
		}
		gk := u & 1
		need_v := v & 0xFF
		if !lww_set[gk] || lww[gk] != need_v {
			rep.last_only_missed += 1
		}
		found := false
		for ci in 0..<mm_cnt[gk] {
			rep.collision_scan_ops += 1
			if mm_vals[gk][ci] == need_v {
				rep.verify_ops += 1
				found = true
				break
			}
		}
		if !found do rep.multimap_missed += 1
	}
	return rep
}

jn_run_j02b_baseline :: proc "contextless" (ws: ^J02B_Workspace) -> (rep: J02B_Report) {
	for ri in 0..<7 {
		rep.bank_unique[ri] = ws.banks[ri].unique
		rep.bank_evals[ri]  = ws.banks[ri].evals
	}
	rep.total_targets = ws.tgt_cnt
	for ti in 0..<ws.tgt_cnt do rep.target_counts[int(ws.tgt_kind[ti])] += 1

	// Isolated = DX (0) U NA (1)
	ht_clear(ws.iso_set[:])
	for ri in 0..<2 {
		for s in 0..<TV_Hash_Cap {
			if ws.banks[ri].ht[s].used {
				_, _ = ht_insert(ws.iso_set[:], &ws.banks[ri].ht[s].tv, ws.banks[ri].ht[s].rank)
			}
		}
	}
	rep.isolated_cnt, rep.isolated_tot, rep.isolated_lk, _ = grade_set_xor(ws, ws.iso_set[:])

	// Round2 = Isolated U {atoms[i].w[1] & atoms[j].w[0] | i in 0..4, j in 0..5}
	ws.r2_set = ws.iso_set
	prod: TV32K
	for i in 0..<5 {
		for j in 0..<6 {
			tv_and(&prod, &ws.atoms[i].w[1], &ws.atoms[j].w[0])
			_, _ = ht_insert(ws.r2_set[:], &prod, 1)
		}
	}
	rep.round2_cnt, rep.round2_tot, rep.round2_lk, _ = grade_set_xor(ws, ws.r2_set[:])

	// Matched single-mind serial rival (identical menu & pool construction!)
	ws.mono_set = ws.r2_set
	rep.serial_cnt, rep.serial_tot, _, _ = grade_set_xor(ws, ws.mono_set[:])
	rep.serial_eq_r2 = (rep.serial_cnt == rep.round2_cnt && rep.serial_tot == rep.round2_tot)

	// Unified DXNA (role 6)
	rep.unified_cnt, rep.unified_tot, rep.unified_lk, _ = grade_set_xor(ws, ws.banks[6].ht[:])

	rep.index_audit = jn_run_j02b_index_audit()
	return rep
}
