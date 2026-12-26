package glasswing_tempest

// Complete exact-parity Odin port of Glasswing v3 (Suites 1..5) and v4 (Suites 1..5).
// Uses package-level scratch buffers for zero heap allocation and minimal stack depth.
// Zero floats, zero `do`, zero edits to frozen roots. Tag: Tempest.

import "core:fmt"
import "core:strings"

// Package-level static scratch (single-threaded deterministic execution).
@(private) g_X:        [8192]u32
@(private) g_y:        [8192]i8
@(private) g_bt12:     GW_BoolTensor12
@(private) g_bt3:      GW_BoolTensor3
@(private) g_bt4:      GW_BoolTensor4
@(private) g_ssl_a:    GW_ShortlistSimLearner
@(private) g_ssl_b:    GW_ShortlistSimLearner
@(private) g_sv:       GW_ShortlistView
@(private) g_fb:       GW_FallbackScratch
@(private) g_rel:      GW_DictRelStats
@(private) g_mh_pool:  [GW_SHORT_T]GW_MiniHist
@(private) g_ts:       [GW_TRIPLES]GW_Triple
@(private) g_tw_a:     GW_TinyWing
@(private) g_tw_b:     GW_TinyWing
@(private) g_mw:       GW_MetaWingV4
@(private) g_epX:      [8][4096]u32
@(private) g_epY:      [8][4096]i8
@(private) g_teX:      [8][512]u32
@(private) g_teY:      [8][512]i8
@(private) g_hrows:    [GW_L][220]u32
@(private) g_hloss:    [GW_L][220]u8
@(private) g_v2_Xb:    [800][GW_D]i8
@(private) g_v2_Yb:    [800]u32
@(private) g_v2_Hb:    [800]GW_V2_HMask
@(private) g_v2_eX:    [4][768][GW_D]i8
@(private) g_v2_eY:    [4][768]u32
@(private) g_v2_base:  GW_CoCrystalV2
@(private) g_v2_x2s:   GW_Xor2_Scratch
@(private) g_v2_banks: [GW_V2_MAX_POOL]GW_V2BankShelter
@(private) g_l1_s1:    [GW_L][3][GW_D]i16
@(private) g_l1_c2:    [GW_L][3]GW_BoolTensor12
@(private) g_l3_s1:    [4][3][20]i16
@(private) g_l3_m2:    [4][3][190]i16
@(private) g_l3_pool:  [4][GW_SHORT_T]GW_MiniHist

GW_Ocellus_Summary :: struct {
	receipts:                 [16]Ocellus_Receipt,
	count:                    int,
	gauge_13_tie_confirmed:   bool,
	gauge_swap_tie_confirmed: bool,
	causal_refused:           bool,
	missing_witness_refused:  bool,
	missing_hyp_contested:    bool,
	dormant_shelter_neither:  bool,
	s256_perm_invariant:      bool,
}

GW_Run_Summary :: struct {
	v3_leakage_ok:        int,
	v4_leakage_ok:        int,
	index_pair_count:     int,
	index_triple_count:   int,
	index_quad_count:     int,
	gauge_13_equiv:       int,
	gauge_swap_ext_diffs: int,
	v3_rows:              int,
	v4_rows:              int,
	v3_3xor_disj_exact:   int,
	v4_4xor_disj_exact:   int,
	v4_lut6_all_full:     int,
	v4_metawing_tail512:  int,
	v4_metawing_cost:     i64,
	v4_metawing_sh_hits:  i64,
	v4_metawing_alarms:   i64,
	v4_3layer_l2_bps:     int,
	v4_3layer_l3_bps:     int,
	v4_3layer_word_bps:   int,
	v4_3layer_lin_bps:    int,
	ocellus:              GW_Ocellus_Summary,
	mother_sha256_hex:    [64]u8,
}

@(private)
gw_rand_x24 :: #force_inline proc "contextless" (r: ^GW_Rng) -> u32 {
	return gw_rng_next(r) & 0xFF_FFFF
}

@(private)
gw_eval_triple_pm1 :: #force_inline proc "contextless" (x: u32, a, b, c: GW_Maj) -> int {
	return gw_maj_eval_pm1(a, x) * gw_maj_eval_pm1(b, x) * gw_maj_eval_pm1(c, x)
}

@(private)
gw_eval_pair_pm1 :: #force_inline proc "contextless" (x: u32, a, b: GW_Maj) -> int {
	return gw_maj_eval_pm1(a, x) * gw_maj_eval_pm1(b, x)
}

@(private)
gw_pct_err :: #force_inline proc "contextless" (err, den: i64) -> int {
	return int(((den - err) * 10000) / den) if den != 0 else 0
}

@(private)
gw_pct_ok :: #force_inline proc "contextless" (ok, den: i64) -> int {
	return int((ok * 10000) / den) if den != 0 else 0
}

@(private)
gw_push_ocellus :: proc "contextless" (os: ^GW_Ocellus_Summary, r: Ocellus_Receipt) {
	if os.count < len(os.receipts) {
		os.receipts[os.count] = r
		os.count += 1
	}
}

gw_verify_indices :: proc "contextless" () -> (p, t, q: int, ok: bool) {
	p = 0
	for a in 0..<GW_D {
		for b in (a + 1)..<GW_D {
			if gw_pair_index(a, b) != p { return 0, 0, 0, false }
			p += 1
		}
	}
	t = 0
	for a in 0..<GW_D {
		for b in (a + 1)..<GW_D {
			for c in (b + 1)..<GW_D {
				if gw_triple_index(a, b, c) != t { return 0, 0, 0, false }
				t += 1
			}
		}
	}
	q = 0
	for a in 0..<GW_D {
		for b in (a + 1)..<GW_D {
			for c in (b + 1)..<GW_D {
				for d in (c + 1)..<GW_D {
					if gw_quad_index(a, b, c, d) != q { return 0, 0, 0, false }
					q += 1
				}
			}
		}
	}
	ok = (p == GW_PAIRS && t == GW_TRIPLES && q == GW_QUADS)
	return
}

// ============================================================================
// Glasswing v3 Suites 1..5 (exact parity to run_v3_scope.cpp)
// ============================================================================

@(private)
gw_v3_mk_v2_maj5 :: proc "contextless" (r: ^GW_Rng) -> GW_Maj {
	idx: [GW_D]int
	for i in 0..<GW_D { idx[i] = i }
	gw_rng_shuffle_v2_int(r, idx[:])
	m: GW_Maj
	for k in 0..<5 {
		bit := u32(1) << uint(idx[k])
		m.mask |= bit
		sgn_pm1 := 2 * gw_rng_pick(r, 2) - 1
		if sgn_pm1 < 0 { m.sgn |= bit }
	}
	gw_maj_fix(&m)
	return m
}

@(private)
gw_v3_suite1_3xor :: proc(sb: ^strings.Builder, sum: ^GW_Run_Summary) {
	strings.write_string(sb, "suite,regime,method,n_seeds,exact_match,acc_100,mean_acc_x100,min_acc_x100,notes\n")
	k5 := [1]int{5}
	k357 := [3]int{3, 5, 7}
	mnames := [3]string{"off_diag_only", "full_boolean_T3", "anti_collapse_T3"}

	// 1a. Exact reproduction of Tempest V2-1 seeds 301..316
	{
		exact, full100, sum_x100: [3]int
		min_x100 := [3]int{10000, 10000, 10000}
		for seed in 301..<317 {
			r := GW_Rng{x = u32(seed) * 19937111}
			z := [3]GW_Maj{gw_v3_mk_v2_maj5(&r), gw_v3_mk_v2_maj5(&r), gw_v3_mk_v2_maj5(&r)}
			gw_sort_maj_slice(z[:])
			gw_bt3_reset(&g_bt3)
			for t in 0..<4400 {
				x: u32 = 0
				for j in 0..<GW_D {
					if gw_rng_pick(&r, 2) != 0 { x |= u32(1) << uint(j) }
				}
				y := gw_eval_triple_pm1(x, z[0], z[1], z[2])
				g_X[t] = x
				g_y[t] = i8(y)
				if t < 4000 { gw_bt3_add(&g_bt3, x, y) }
			}
			for mode in 0..<3 {
				tr := gw_discover_3xor(&g_bt3, k5[:], 0, mode, 24)
				ok := 200
				if tr.valid {
					ag := 0
					for t in 4000..<4400 {
						if gw_eval_triple_pm1(g_X[t], tr.a, tr.b, tr.c) == int(g_y[t]) { ag += 1 }
					}
					ok = ag if ag >= 400 - ag else 400 - ag
					if gw_maj_eq(tr.a, z[0]) && gw_maj_eq(tr.b, z[1]) && gw_maj_eq(tr.c, z[2]) { exact[mode] += 1 }
				}
				ax := (ok * 10000) / 400
				sum_x100[mode] += ax
				if ax < min_x100[mode] { min_x100[mode] = ax }
				if ok == 400 { full100[mode] += 1 }
			}
		}
		for mode in 0..<3 {
			fmt.sbprintf(sb, "exp1_3xor,tempest_v2_seeds_301_316,%s,16,%d,%d,%d,%d,T=4000_exact_v2_stream\n",
				mnames[mode], exact[mode], full100[mode], sum_x100[mode] / 16, min_x100[mode])
			sum.v3_rows += 1
		}
	}

	// 1b. 32 fresh seeds across 9 regimes
	reg_names := [9]string{
		"disjoint", "overlap_1", "overlap_2", "random_free",
		"triple_overlap_T4096", "triple_overlap_T2048", "mixed_width_357",
		"decoy_maj3_50pct", "paired_compl_ov1_C2zero",
	}
	reg_T := [9]int{4096, 4096, 4096, 4096, 4096, 2048, 6144, 6144, 4096}
	reg_pen := [9]int{0, 0, 0, 0, 0, 0, 80, 0, 0}

	for reg in 0..<9 {
		widths := k357[:] if reg == 6 else k5[:]
		T_tr := reg_T[reg]
		mdl_pen := reg_pen[reg]
		exact, full100, sum_x100: [3]int
		min_x100 := [3]int{10000, 10000, 10000}
		for seed in 1001..<1033 {
			r := GW_Rng{x = u32(seed) * 775729 + u32(reg) * 99991}
			z: [3]GW_Maj
			p: [GW_D]int
			for i in 0..<GW_D { p[i] = i }
			gw_rng_shuffle_int(&r, p[:])
			from_arr :: proc "contextless" (rr: ^GW_Rng, arr: []int) -> GW_Maj {
				m: GW_Maj
				for idx in arr { m.mask |= u32(1) << uint(idx) }
				m.sgn = gw_rng_next(rr) & m.mask
				gw_maj_fix(&m)
				return m
			}
			switch reg {
			case 0:
				z[0] = from_arr(&r, p[0:5])
				z[1] = from_arr(&r, p[5:10])
				z[2] = from_arr(&r, p[10:15])
			case 1:
				s1 := [5]int{p[0], p[5], p[6], p[7], p[8]}
				s2 := [5]int{p[5], p[9], p[10], p[11], p[12]}
				z[0] = from_arr(&r, p[0:5])
				z[1] = from_arr(&r, s1[:])
				z[2] = from_arr(&r, s2[:])
			case 2:
				s1 := [5]int{p[0], p[1], p[5], p[6], p[7]}
				z[0] = from_arr(&r, p[0:5])
				z[1] = from_arr(&r, s1[:])
				z[2] = from_arr(&r, p[8:13])
			case 3:
				for {
					z[0] = gw_maj_random_k(&r, 5)
					z[1] = gw_maj_random_k(&r, 5)
					z[2] = gw_maj_random_k(&r, 5)
					if !gw_maj_eq(z[0], z[1]) && !gw_maj_eq(z[1], z[2]) && !gw_maj_eq(z[0], z[2]) { break }
				}
			case 4, 5:
				s1 := [5]int{p[0], p[5], p[6], p[7], p[8]}
				s2 := [5]int{p[0], p[9], p[10], p[11], p[12]}
				z[0] = from_arr(&r, p[0:5])
				z[1] = from_arr(&r, s1[:])
				z[2] = from_arr(&r, s2[:])
			case 6:
				z[0] = from_arr(&r, p[0:3])
				z[1] = from_arr(&r, p[3:8])
				z[2] = from_arr(&r, p[8:15])
			case 7:
				p2: [20]int
				for i in 0..<20 { p2[i] = i }
				gw_rng_shuffle_int(&r, p2[:])
				z[0] = from_arr(&r, p2[0:5])
				z[1] = from_arr(&r, p2[5:10])
				z[2] = from_arr(&r, p2[10:15])
			case:
				s1 := [5]int{p[0], p[5], p[6], p[7], p[8]}
				z[0] = from_arr(&r, p[0:5])
				z[1] = from_arr(&r, s1[:])
				z[2] = from_arr(&r, p[9:14])
			}
			gw_sort_maj_slice(z[:])
			decoy := GW_Maj{mask = (1 << 20) | (1 << 21) | (1 << 22), sgn = 0}
			gw_bt3_reset(&g_bt3)
			last_x: u32 = 0
			for t in 0..<T_tr {
				x := gw_rand_x24(&r)
				if reg == 8 && (t & 1) != 0 { x = last_x ~ 0xFF_FFFF }
				last_x = x
				y := gw_eval_triple_pm1(x, z[0], z[1], z[2])
				if reg == 7 && ((x >> 23) & 1) == 0 { y = gw_maj_eval_pm1(decoy, x) }
				gw_bt3_add(&g_bt3, x, y)
			}
			for t in 0..<1000 {
				x := gw_rand_x24(&r)
				g_X[t] = x
				g_y[t] = i8(gw_eval_triple_pm1(x, z[0], z[1], z[2]))
			}
			for mode in 0..<3 {
				tr := gw_discover_3xor(&g_bt3, widths, mdl_pen, mode, 24)
				ok := 500
				if tr.valid {
					ag := 0
					for t in 0..<1000 {
						if gw_eval_triple_pm1(g_X[t], tr.a, tr.b, tr.c) == int(g_y[t]) { ag += 1 }
					}
					ok = ag if ag >= 1000 - ag else 1000 - ag
					if gw_maj_eq(tr.a, z[0]) && gw_maj_eq(tr.b, z[1]) && gw_maj_eq(tr.c, z[2]) { exact[mode] += 1 }
				}
				ax := (ok * 10000) / 1000
				sum_x100[mode] += ax
				if ax < min_x100[mode] { min_x100[mode] = ax }
				if ok == 1000 { full100[mode] += 1 }
			}
		}
		if reg == 0 { sum.v3_3xor_disj_exact = exact[2] }
		for mode in 0..<3 {
			fmt.sbprintf(sb, "exp1_3xor,%s,%s,32,%d,%d,%d,%d,T=%d_pen=%d\n",
				reg_names[reg], mnames[mode], exact[mode], full100[mode], sum_x100[mode] / 32, min_x100[mode], T_tr, mdl_pen)
			sum.v3_rows += 1
		}
	}
	if rec, ok := gw_ocellus_emit_discovery(
		0x4757_3001, 10000, 10000,
		Causal_Stamp{source_epoch = 4096, available_epoch = 4096, origin_root = 0x5633_0001},
		0xA0C3_0001_0001, 2024, 0x00FF_FFFF, sum.v3_3xor_disj_exact == 32,
	); ok {
		gw_push_ocellus(&sum.ocellus, rec)
	}
}

@(private)
gw_v3_suite2_width_and_gauge :: proc(sb: ^strings.Builder, sum: ^GW_Run_Summary) {
	k_all := [5]int{1, 3, 5, 7, 9}
	pens := [3]int{0, 80, 150}
	for pi_pen in 0..<3 {
		pen := pens[pi_pen]
		tot := 0
		for ki in 0..<5 {
			kt := k_all[ki]
			ok := 0
			for seed in 2001..<2051 {
				r := GW_Rng{x = u32(seed) * 1000003 + u32(kt) * 7919}
				m := gw_maj_random_k(&r, kt)
				m1: [GW_D]i64
				for _ in 0..<1024 {
					x := gw_rand_x24(&r)
					y := gw_maj_eval_pm1(m, x)
					for i in 0..<GW_D {
						xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
						m1[i] += i64(xi * y)
					}
				}
				kh, _ := gw_infer_width_mf(&m1, k_all[:], pen)
				vv: [GW_D]i8
				mh := gw_top_k_maj(&m1, kh, &vv)
				if kh == kt && gw_maj_eq(mh, m) { ok += 1 }
			}
			tot += ok
			fmt.sbprintf(sb, "exp2_width1,k%d_pen%d,matched_filter,50,%d,%d,%d,%d,T=1024\n",
				kt, pen, ok, ok, (ok * 10000) / 50, 10000 if ok == 50 else 0)
			sum.v3_rows += 1
		}
		fmt.sbprintf(sb, "exp2_width1,total_pen%d,matched_filter,250,%d,%d,%d,0,T=1024\n",
			pen, tot, tot, (tot * 10000) / 250)
		sum.v3_rows += 1
	}

	// 2b. (1,3) 3-way gauge symmetry exhaustive on 8 rows
	{
		eval3 :: proc "contextless" (mask, sgn, x: int) -> int {
			ones := gw_pop32(u32((x ~ sgn) & mask))
			return 1 if ones * 2 >= gw_pop32(u32(mask)) else -1
		}
		ref: [8]int
		for x in 0..<8 { ref[x] = eval3(1, 0, x) * eval3(7, 0, x) }
		pairs_m := [3][2]int{{1, 7}, {2, 7}, {4, 7}}
		pairs_s := [3][2]int{{0, 0}, {0, 4}, {0, 2}}
		equiv := 0
		for p in 0..<3 {
			same := true
			neg := true
			for x in 0..<8 {
				v := eval3(pairs_m[p][0], pairs_s[p][0], x) * eval3(pairs_m[p][1], pairs_s[p][1], x)
				if v != ref[x] { same = false }
				if v != -ref[x] { neg = false }
			}
			if same || neg { equiv += 1 }
		}
		assert(equiv == 3)
		sum.gauge_13_equiv = equiv
		fmt.sbprintf(sb, "exp2_gauge13,exhaustive_8rows,3way_symmetry,8,%d,3,10000,10000,VERIFIED_EXACT\n", equiv)
		sum.v3_rows += 1

		gr, gok := gw_ocellus_compare_gauge_pair(
			0x13_0001, 10000, 10000,
			0x13_0002, 10000, 10000,
			Causal_Stamp{source_epoch = 8, available_epoch = 8, origin_root = 0x13_CAFE},
			0, 8,
		)
		sum.ocellus.gauge_13_tie_confirmed = gok && gr.identity == .Confirmed_Tie && gr.belnap == .True
		gw_push_ocellus(&sum.ocellus, gr)
	}

	// 2c. Mixed-width 2-XOR across 7 pairs
	wpairs := [7][2]int{{1, 3}, {1, 5}, {3, 5}, {3, 7}, {5, 7}, {5, 9}, {7, 9}}
	dnames := [3]string{"C2_off", "C2_full", "C2_anti_collapse"}
	for pi in 0..<7 {
		k1 := wpairs[pi][0]
		k2 := wpairs[pi][1]
		for dm in 0..<3 {
			exact := 0
			full100 := 0
			sum_x100 := 0
			min_x100 := 10000
			for seed in 3001..<3033 {
				r := GW_Rng{x = u32(seed) * 10007 + u32(pi) * 9973}
				f1 := gw_maj_random_k(&r, k1)
				f2 := gw_maj_random_k(&r, k2)
				for gw_maj_eq(f1, f2) { f2 = gw_maj_random_k(&r, k2) }
				if gw_maj_lt(f2, f1) { f1, f2 = f2, f1 }
				gw_bt12_reset(&g_bt12)
				for _ in 0..<4096 {
					x := gw_rand_x24(&r)
					gw_bt12_add(&g_bt12, x, gw_eval_pair_pm1(x, f1, f2))
				}
				for t in 0..<1000 {
					x := gw_rand_x24(&r)
					g_X[t] = x
					g_y[t] = i8(gw_eval_pair_pm1(x, f1, f2))
				}
				pr := gw_discover_2xor(&g_bt12, k_all[:], 0, dm, 16)
				ok := 500
				if pr.valid {
					ag := 0
					for t in 0..<1000 {
						if gw_eval_pair_pm1(g_X[t], pr.a, pr.b) == int(g_y[t]) { ag += 1 }
					}
					ok = ag if ag >= 1000 - ag else 1000 - ag
					if gw_maj_eq(pr.a, f1) && gw_maj_eq(pr.b, f2) { exact += 1 }
				}
				ax := (ok * 10000) / 1000
				sum_x100 += ax
				if ax < min_x100 { min_x100 = ax }
				if ok == 1000 { full100 += 1 }
			}
			fmt.sbprintf(sb, "exp2_width2,2xor_k%d_k%d,%s,32,%d,%d,%d,%d,pen=0_T=4096\n",
				k1, k2, dnames[dm], exact, full100, sum_x100 / 32, min_x100)
			sum.v3_rows += 1
		}
	}

	// 2d. OOV boundary tests
	k_with_even := [9]int{1, 2, 3, 4, 5, 6, 7, 8, 9}
	evens := [3]int{2, 4, 6}
	for ei in 0..<3 {
		ke := evens[ei]
		exact_odd := 0
		exact_all := 0
		sum_odd := 0
		sum_all := 0
		for seed in 3501..<3533 {
			r := GW_Rng{x = u32(seed) * 44497 + u32(ke) * 331}
			m := gw_maj_random_k(&r, ke)
			m1: [GW_D]i64
			for _ in 0..<1024 {
				x := gw_rand_x24(&r)
				y := gw_maj_eval_pm1(m, x)
				for i in 0..<GW_D {
					xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
					m1[i] += i64(xi * y)
				}
			}
			ko, _ := gw_infer_width_mf(&m1, k_all[:], 0)
			ka, _ := gw_infer_width_mf(&m1, k_with_even[:], 0)
			vv: [GW_D]i8
			mo := gw_top_k_maj(&m1, ko, &vv)
			ma := gw_top_k_maj(&m1, ka, &vv)
			if gw_maj_eq(ma, m) && ka == ke { exact_all += 1 }
			if gw_maj_eq(mo, m) && ko == ke { exact_odd += 1 }
			ago := 0
			aga := 0
			for _ in 0..<1000 {
				x := gw_rand_x24(&r)
				y := gw_maj_eval_pm1(m, x)
				if gw_maj_eval_pm1(mo, x) == y { ago += 1 }
				if gw_maj_eval_pm1(ma, x) == y { aga += 1 }
			}
			sum_odd += (ago if ago >= 1000 - ago else 1000 - ago) * 10
			sum_all += (aga if aga >= 1000 - aga else 1000 - aga) * 10
		}
		fmt.sbprintf(sb, "exp2_oov,even_k%d,odd_vocab_only,32,%d,0,%d,0,tie_plus1\n", ke, exact_odd, sum_odd / 32)
		fmt.sbprintf(sb, "exp2_oov,even_k%d,full_vocab_1to9,32,%d,0,%d,0,tie_plus1\n", ke, exact_all, sum_all / 32)
		sum.v3_rows += 2
	}
	{
		sum_ltf := 0
		full_ltf := 0
		for seed in 3601..<3633 {
			r := GW_Rng{x = u32(seed) * 8191}
			p: [GW_D]int
			for i in 0..<GW_D { p[i] = i }
			gw_rng_shuffle_int(&r, p[:])
			sgn: [5]int
			for k in 0..<5 { sgn[k] = 2 * gw_rng_pick(&r, 2) - 1 }
			eval_ltf :: proc "contextless" (x: u32, pp: ^[GW_D]int, sg: ^[5]int) -> int {
				s := 0
				for k in 0..<5 {
					xi := 1 if ((x >> uint(pp[k])) & 1) != 0 else -1
					wt := 2 if k == 0 else 1
					s += wt * sg[k] * xi
				}
				return 1 if s >= 0 else -1
			}
			m1: [GW_D]i64
			for _ in 0..<1024 {
				x := gw_rand_x24(&r)
				y := eval_ltf(x, &p, &sgn)
				for i in 0..<GW_D {
					xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
					m1[i] += i64(xi * y)
				}
			}
			kh, _ := gw_infer_width_mf(&m1, k_all[:], 0)
			vv: [GW_D]i8
			mh := gw_top_k_maj(&m1, kh, &vv)
			ag := 0
			for _ in 0..<1000 {
				x := gw_rand_x24(&r)
				if gw_maj_eval_pm1(mh, x) == eval_ltf(x, &p, &sgn) { ag += 1 }
			}
			ok := ag if ag >= 1000 - ag else 1000 - ag
			sum_ltf += ok * 10
			if ok == 1000 { full_ltf += 1 }
		}
		fmt.sbprintf(sb, "exp2_oov,skewed_ltf_2_1_1_1_1,unweighted_maj_mf,32,0,%d,%d,0,honest_limit\n", full_ltf, sum_ltf / 32)
		sum.v3_rows += 1
	}
	w3_sets := [2][3]int{{1, 3, 5}, {5, 7, 9}}
	for ws in 0..<2 {
		exact := 0
		full100 := 0
		sum_x := 0
		min_x := 10000
		for seed in 3701..<3733 {
			r := GW_Rng{x = u32(seed) * 65521 + u32(ws) * 1013}
			p: [GW_D]int
			for i in 0..<GW_D { p[i] = i }
			gw_rng_shuffle_int(&r, p[:])
			fa :: proc "contextless" (rr: ^GW_Rng, pp: ^[GW_D]int, off, cnt: int) -> GW_Maj {
				m: GW_Maj
				for i in 0..<cnt { m.mask |= u32(1) << uint(pp[off + i]) }
				m.sgn = gw_rng_next(rr) & m.mask
				gw_maj_fix(&m)
				return m
			}
			a0 := w3_sets[ws][0]
			a1 := w3_sets[ws][1]
			a2 := w3_sets[ws][2]
			z := [3]GW_Maj{fa(&r, &p, 0, a0), fa(&r, &p, a0, a1), fa(&r, &p, a0 + a1, a2)}
			gw_sort_maj_slice(z[:])
			gw_bt3_reset(&g_bt3)
			for _ in 0..<6144 {
				x := gw_rand_x24(&r)
				gw_bt3_add(&g_bt3, x, gw_eval_triple_pm1(x, z[0], z[1], z[2]))
			}
			tr := gw_discover_3xor(&g_bt3, k_all[:], 80, 2, 24)
			ok := 500
			if tr.valid {
				ag := 0
				for _ in 0..<1000 {
					x := gw_rand_x24(&r)
					if gw_eval_triple_pm1(x, tr.a, tr.b, tr.c) == gw_eval_triple_pm1(x, z[0], z[1], z[2]) { ag += 1 }
				}
				ok = ag if ag >= 1000 - ag else 1000 - ag
				if gw_maj_eq(tr.a, z[0]) && gw_maj_eq(tr.b, z[1]) && gw_maj_eq(tr.c, z[2]) { exact += 1 }
			}
			ax := ok * 10
			sum_x += ax
			if ax < min_x { min_x = ax }
			if ok == 1000 { full100 += 1 }
		}
		fmt.sbprintf(sb, "exp2_oov,3xor_%d_%d_%d,anti_collapse_T3,32,%d,%d,%d,%d,T=6144_pen=80\n",
			w3_sets[ws][0], w3_sets[ws][1], w3_sets[ws][2], exact, full100, sum_x / 32, min_x)
		sum.v3_rows += 1
	}
}

@(private)
gw_v3_suite3_memory_and_shortlist :: proc(sb: ^strings.Builder, sum: ^GW_Run_Summary) {
	tk_names := [4]string{"balanced", "unbalanced", "skewed_4211", "pure_3xor"}
	for tk in 0..<4 {
		rec8 := 0
		rec10 := 0
		fb_caught := 0
		fb_exact := 0
		fb_bad_agreed := 0
		for trial in 0..<200 {
			r := GW_Rng{x = u32(5001 + trial) * 13331 + u32(tk) * 977}
			g: GW_Gate
			g.a = 0; g.b = 1; g.c = 2
			if tk == 0 {
				for z in 0..<8 { g.tab[z] = u8(z & 3) }
				gw_rng_shuffle_u8(&r, g.tab[:])
			} else if tk == 1 {
				for z in 0..<8 { g.tab[z] = u8(gw_rng_pick(&r, 4)) }
			} else if tk == 2 {
				sk := [8]u8{0, 0, 0, 0, 1, 1, 2, 3}
				gw_rng_shuffle_u8(&r, sk[:])
				g.tab = sk
			} else {
				p0 := u8(gw_rng_pick(&r, 2))
				p1 := u8(gw_rng_pick(&r, 2))
				for z in 0..<8 {
					par := u8(((z >> 0) ~ (z >> 1) ~ (z >> 2)) & 1)
					g.tab[z] = (par ~ p0) | ((par ~ p1) << 1)
				}
			}
			g_rel = {}
			for _ in 0..<64 {
				u := gw_rand_x24(&r)
				gw_rel_add(&g_rel, u, 24, u32(gw_gate_eval(&g, u)))
			}
			score: [24]int
			id: [24]int
			for i in 0..<24 {
				id[i] = i
				best := 0
				for ch in 0..<3 {
					s1 := int(gw_iabs32(i32(g_rel.m1[0][ch][i])))
					mx2 := 0
					for k in 0..<24 {
						if k == i { continue }
						v := int(gw_iabs32(i32(g_rel.m2[0][ch][gw_pair_index(i, k)])))
						if v > mx2 { mx2 = v }
					}
					if s1 + mx2 > best { best = s1 + mx2 }
				}
				score[i] = best
			}
			for i in 1..<24 {
				ki := id[i]
				kv := score[ki]
				j := i - 1
				for j >= 0 && (score[id[j]] < kv || (score[id[j]] == kv && id[j] > ki)) {
					id[j + 1] = id[j]
					j -= 1
				}
				id[j + 1] = ki
			}
			f8 := 0
			for i in 0..<8 { if id[i] < 3 { f8 += 1 } }
			f10 := 0
			for i in 0..<10 { if id[i] < 3 { f10 += 1 } }
			if f8 == 3 { rec8 += 1 }
			if f10 == 3 { rec10 += 1 }

			if tk == 3 || tk == 1 {
				tc := 0
				for a in 0..<24 {
					for b in (a + 1)..<24 {
						for c in (b + 1)..<24 {
							g_ts[tc] = GW_Triple{i = u8(a), j = u8(b), k = u8(c)}
							tc += 1
						}
					}
				}
				top8: [8]int
				for i in 0..<8 { top8[i] = id[i] }
				for i in 1..<8 {
					kv := top8[i]
					j := i - 1
					for j >= 0 && top8[j] > kv { top8[j + 1] = top8[j]; j -= 1 }
					top8[j + 1] = kv
				}
				mc := 0
				for i in 0..<8 {
					for j in (i + 1)..<8 {
						for k in (j + 1)..<8 {
							g_mh_pool[mc] = GW_MiniHist{rows = 0, a = u8(top8[i]), b = u8(top8[j]), c = u8(top8[k]), loss = 0}
							mc += 1
						}
					}
				}
				for _ in 0..<64 {
					u := gw_rand_x24(&r)
					yv := gw_gate_eval(&g, u)
					for k in 0..<mc {
						rk := gw_mh_key(&g_mh_pool[k], u)
						sv := gw_mh_get_sym(&g_mh_pool[k], rk)
						if sv < 0 { gw_mh_set_sym(&g_mh_pool[k], rk, yv) }
						else if sv != yv && g_mh_pool[k].loss < 255 { g_mh_pool[k].loss += 1 }
					}
				}
				bk := 0
				for k in 1..<mc { if g_mh_pool[k].loss < g_mh_pool[bk].loss { bk = k } }
				if g_mh_pool[bk].loss > 0 || f8 != 3 {
					if g_mh_pool[bk].loss > 0 { fb_caught += 1 }
					g_fb = {}
					for t in 0..<96 {
						u := gw_rand_x24(&r)
						yv := gw_gate_eval(&g, u)
						if t >= 32 {
							votes: [4]int
							best := 10000
							unk := 0
							for k in 0..<tc {
								e := int(g_fb.loss[k])
								rk := gw_triple_key(&g_ts[k], u)
								if e < best { best = e; votes = {}; unk = 0 }
								if e == best {
									sv := gw_fb_get_sym(&g_fb, k, rk)
									if sv >= 0 { votes[sv] += 1 } else { unk += 1 }
								}
							}
							nz := 0
							pick := 0
							for i in 0..<4 {
								if votes[i] != 0 { nz += 1 }
								if votes[i] > votes[pick] { pick = i }
							}
							if best == 0 && unk == 0 && nz == 1 && pick != yv { fb_bad_agreed += 1 }
						}
						for k in 0..<tc {
							rk := gw_triple_key(&g_ts[k], u)
							sv := gw_fb_get_sym(&g_fb, k, rk)
							if sv < 0 { gw_fb_set_sym(&g_fb, k, rk, yv) }
							else if sv != yv && g_fb.loss[k] < 255 { g_fb.loss[k] += 1 }
						}
					}
					b2 := 0
					for k in 1..<tc { if g_fb.loss[k] < g_fb.loss[b2] { b2 = k } }
					if g_fb.loss[b2] == 0 && g_ts[b2].i == 0 && g_ts[b2].j == 1 && g_ts[b2].k == 2 { fb_exact += 1 }
				}
			}
		}
		fmt.sbprintf(sb, "exp3_shortlist_recall,%s,top8_56_top10_120,200,%d,%d,%d,%d,fb_caught=%d_fb_exact=%d_fb_bad_agreed=%d\n",
			tk_names[tk], rec8, rec10, (rec8 * 10000) / 200, (rec10 * 10000) / 200, fb_caught, fb_exact, fb_bad_agreed)
		sum.v3_rows += 1
	}

	// 3b. 5,000 leakage checks on ShortlistSimLearner
	{
		gw_ssl_reset(&g_ssl_a)
		r := GW_Rng{x = 4182026}
		a0, b0: GW_Pool
		gw_pool_init(&a0, &r)
		gw_pool_init(&b0, &r)
		pr: [2]GW_Program
		gw_program_init(&pr[0], &r, false, 0)
		gw_program_init(&pr[1], &r, false, 0)
		ok_cnt := 0
		for t in 0..<5000 {
			x := gw_rand_x24(&r)
			c := gw_rng_pick(&r, 2)
			y := gw_program_label(&pr[c], x, &a0, &b0, 0 if t < 2500 else 4095)
			g_ssl_b = g_ssl_a
			pa := gw_ssl_step(&g_ssl_a, x, c, y, 3)
			pb := gw_ssl_step(&g_ssl_b, x, c, y ~ 0xF_FFFF, 3)
			assert(pa.word == pb.word && pa.agreed == pb.agreed && pa.missing_hyp == pb.missing_hyp)
			ok_cnt += 1
		}
		sum.v3_leakage_ok = ok_cnt
		fmt.sbprintf(sb, "exp3_leakage,5000_label_flips,shortlist_sim_shelter,5000,%d,5000,10000,10000,PASS_ZERO_LEAKAGE\n", ok_cnt)
		sum.v3_rows += 1
	}

	// 3c. Full Simultaneous-Change Integration on 32 fresh seeds (701..732)
	scens := [5]int{0, 6, 8, 9, 10}
	snames := [5]string{"joint", "unbalanced", "pairedEven", "newSkills", "pure3xor_gates"}
	pnames := [7]string{"short_bal", "short_plain", "short_plain_fb", "shelter_keep_fb", "shelter_disc_fb", "erase_fb", "reuse_1st_fb"}
	for si in 0..<5 {
		scen := scens[si]
		for pol in 0..<7 {
			if scen == 0 && !(pol == 0 || pol == 2 || pol == 3 || pol == 4 || pol == 5 || pol == 6) { continue }
			if scen == 6 && !(pol == 0 || pol == 1 || pol == 2) { continue }
			if scen == 8 && !(pol == 2 || pol == 3 || pol == 6) { continue }
			if scen == 9 && !(pol == 3 || pol == 4 || pol == 5) { continue }
			if scen == 10 && !(pol == 1 || pol == 2) { continue }

			n_f32, e_f32, n_n32, e_n32, w_n32, n_all, e_all, w_all: i64
			ag_tot, bad_ag, ag_comp, bad_comp, checks, fbs, lin_c, discs, miss_h: i64
			for seed in 701..<733 {
				r := GW_Rng{x = u32(seed) * 775729}
				a, b: GW_Pool
				gw_pool_init(&a, &r)
				gw_pool_init(&b, &r)
				p: [2][2]GW_Program
				tk := 4 if scen == 8 else (3 if scen == 10 else 0)
				for i in 0..<2 {
					for j in 0..<2 {
						gw_program_init(&p[i][j], &r, false, tk)
					}
				}
				if scen == 6 {
					for j in 0..<2 {
						for g in 0..<GW_L {
							for z in 0..<8 {
								p[1][j].g[g].tab[z] = u8(gw_rng_pick(&r, 4))
							}
						}
					}
				}
				lens := [4]int{2891 + gw_rng_pick(&r, 733), 2917 + gw_rng_pick(&r, 733), 2841 + gw_rng_pick(&r, 733), 2701 + gw_rng_pick(&r, 733)}
				other := GW_Rng{x = u32(seed) * 155093}
				fresh: GW_Pool
				gw_pool_init(&fresh, &other)
				mix := gw_rng_next(&r) & 4095
				for gw_pop32(mix) != 6 { mix = gw_rng_next(&r) & 4095 }

				gw_ssl_reset(&g_ssl_a)
				for ep in 0..<4 {
					which := [4]u32{0, 4095, mix, 4095 ~ mix}
					newp := 1 if (ep == 2 || ep == 3) else 0
					if scen == 9 && ep == 2 { a = fresh; which[2] = 0 }
					last: u32 = 0
					ctx := 0
					prev_c := g_ssl_a.calls
					prev_p := g_ssl_a.parked
					for i in 0..<lens[ep] {
						x := gw_rand_x24(&r)
						c := gw_rng_pick(&r, 2)
						if scen == 8 {
							if (i & 1) != 0 { x = last ~ 0xFF_FFFF; c = ctx }
							else { last = x; ctx = c }
						}
						y := gw_program_label(&p[newp][c], x, &a, &b, which[ep])
						rec := 0
						for u in 0..<GW_N {
							src := b.f[u] if ((which[ep] >> uint(u)) & 1) != 0 else a.f[u]
							if gw_dict_has(&g_ssl_a.bank, src) { rec += 1 }
						}
						full := (rec == 12)
						pr := gw_ssl_step(&g_ssl_a, x, c, y, pol)
						if ep == 2 {
							eb := i64(gw_pop32(pr.word ~ y))
							ew := i64(1) if pr.word != y else i64(0)
							n_all += 1; e_all += eb; w_all += ew
							if i < 32 { n_f32 += 1; e_f32 += eb }
							if i >= 32 && i < 64 { n_n32 += 1; e_n32 += eb; w_n32 += ew }
							ag_tot += i64(gw_pop32(pr.agreed))
							bad_ag += i64(gw_pop32(pr.agreed & (pr.word ~ y)))
							if full {
								ag_comp += i64(gw_pop32(pr.agreed))
								bad_comp += i64(gw_pop32(pr.agreed & (pr.word ~ y)))
							}
						}
					}
					if ep == 2 {
						lin_c += i64(g_ssl_a.calls - prev_c)
						discs += i64(g_ssl_a.parked - prev_p)
					}
				}
				checks += i64(g_ssl_a.total_checks + g_ssl_a.v[0].checks_done + g_ssl_a.v[1].checks_done)
				fbs += i64(g_ssl_a.total_fb_triggers + g_ssl_a.v[0].fallback_triggers + g_ssl_a.v[1].fallback_triggers)
				miss_h += i64(g_ssl_a.total_missing_hyp)
			}
			fmt.sbprintf(sb, "exp3_sim_ep2,%s,%s,32,f32=%d,n32=%d,n32w=%d,all=%d,ag=%d/%d_comp=%d/%d_fb=%d_lin=%d_disc=%d_mh=%d_chk=%d\n",
				snames[si], pnames[pol],
				gw_pct_err(e_f32, n_f32 * 20), gw_pct_err(e_n32, n_n32 * 20),
				gw_pct_err(w_n32, n_n32), gw_pct_err(e_all, n_all * 20),
				bad_ag, ag_tot, bad_comp, ag_comp, fbs, lin_c, discs, miss_h, checks)
			sum.v3_rows += 1
		}
	}
}

@(private)
GW_Rule :: struct {
	f:     [3]GW_Maj,
	k:     int,
	valid: bool,
}

@(private)
gw_rule_eval :: proc "contextless" (rl: ^GW_Rule, x: u32) -> int {
	y := 1
	for i in 0..<rl.k { y *= gw_maj_eval_pm1(rl.f[i], x) }
	return y
}

@(private)
gw_rule_eq :: proc "contextless" (a, b: ^GW_Rule) -> bool {
	if a.k != b.k { return false }
	for i in 0..<a.k { if !gw_maj_eq(a.f[i], b.f[i]) { return false } }
	return true
}

@(private)
gw_rule_acc :: proc "contextless" (rl: ^GW_Rule, X: []u32, Y: []i8, n: int) -> int {
	if !rl.valid { return 5000 }
	ag := 0
	for t in 0..<n { if gw_rule_eval(rl, X[t]) == int(Y[t]) { ag += 1 } }
	best := ag if ag >= n - ag else n - ag
	return (best * 10000) / n
}

@(private)
gw_v3_suite4_smith_meta :: proc(sb: ^strings.Builder, sum: ^GW_Run_Summary) {
	k_all := [5]int{1, 3, 5, 7, 9}
	k5 := [1]int{5}

	scan_tags := [8]string{"2xor_1_5", "2xor_3_5", "2xor_3_7", "2xor_5_5", "2xor_7_9", "3xor_disjoint", "3xor_ov1", "3xor_ov2"}
	scan_kind := [8]int{0, 0, 0, 0, 0, 1, 2, 3}
	scan_k1   := [8]int{1, 3, 3, 5, 7, 5, 5, 5}
	scan_k2   := [8]int{5, 5, 7, 5, 9, 5, 5, 5}
	for si in 0..<8 {
		kind := scan_kind[si]
		k1 := scan_k1[si]
		k2 := scan_k2[si]
		mn := 1_000_000_000
		mx := 0
		vals: [100]int
		for s in 0..<100 {
			r := GW_Rng{x = u32(8001 + s) * 31337 + u32(kind) * 4099 + u32(k1 * 17 + k2)}
			gw_bt12_reset(&g_bt12)
			f: [3]GW_Maj
			if kind == 0 {
				f[0] = gw_maj_random_k(&r, k1)
				f[1] = gw_maj_random_k(&r, k2)
				for gw_maj_eq(f[0], f[1]) { f[1] = gw_maj_random_k(&r, k2) }
			} else {
				p: [GW_D]int
				for i in 0..<GW_D { p[i] = i }
				gw_rng_shuffle_int(&r, p[:])
				fa :: proc "contextless" (rr: ^GW_Rng, arr: []int) -> GW_Maj {
					m: GW_Maj
					for idx in arr { m.mask |= u32(1) << uint(idx) }
					m.sgn = gw_rng_next(rr) & m.mask
					gw_maj_fix(&m)
					return m
				}
				if kind == 1 {
					f[0] = fa(&r, p[0:5]); f[1] = fa(&r, p[5:10]); f[2] = fa(&r, p[10:15])
				} else if kind == 2 {
					s1 := [5]int{p[0], p[5], p[6], p[7], p[8]}
					f[0] = fa(&r, p[0:5]); f[1] = fa(&r, s1[:]); f[2] = fa(&r, p[9:14])
				} else {
					s1 := [5]int{p[0], p[1], p[5], p[6], p[7]}
					f[0] = fa(&r, p[0:5]); f[1] = fa(&r, s1[:]); f[2] = fa(&r, p[8:13])
				}
			}
			for _ in 0..<512 {
				x := gw_rand_x24(&r)
				y := gw_eval_pair_pm1(x, f[0], f[1]) if kind == 0 else gw_eval_triple_pm1(x, f[0], f[1], f[2])
				gw_bt12_add(&g_bt12, x, y)
			}
			e := int(gw_bt12_top20_c2_energy(&g_bt12))
			vals[s] = e
			if e < mn { mn = e }
			if e > mx { mx = e }
		}
		for i in 1..<100 {
			kv := vals[i]
			j := i - 1
			for j >= 0 && vals[j] > kv { vals[j + 1] = vals[j]; j -= 1 }
			vals[j + 1] = kv
		}
		fmt.sbprintf(sb, "exp4_energy512,%s,top20_abs_c2,100,%d,%d,%d,%d,p10=%d_p90=%d\n",
			scan_tags[si], mn, vals[50], mx, mx - mn, vals[10], vals[90])
		sum.v3_rows += 1
	}

	bnames := [2]string{"standard_8ep_mixed37", "drift_8ep_hard79"}
	cnames := [6]string{"fixed_M1", "fixed_C2", "fixed_C3", "fixed_ladder", "naive_win_256max", "smith_rule_512top20"}
	costs := [3]int{24, 276, 2024}

	mk_3 :: proc "contextless" (r: ^GW_Rng) -> GW_Rule {
		p: [GW_D]int
		for i in 0..<GW_D { p[i] = i }
		gw_rng_shuffle_int(r, p[:])
		s1 := [5]int{p[0], p[5], p[6], p[7], p[8]}
		fa :: proc "contextless" (rr: ^GW_Rng, arr: []int) -> GW_Maj {
			m: GW_Maj
			for idx in arr { m.mask |= u32(1) << uint(idx) }
			m.sgn = gw_rng_next(rr) & m.mask
			gw_maj_fix(&m)
			return m
		}
		rl := GW_Rule{k = 3, valid = true}
		rl.f[0] = fa(r, p[0:5]); rl.f[1] = fa(r, s1[:]); rl.f[2] = fa(r, p[9:14])
		gw_sort_maj_slice(rl.f[:3])
		return rl
	}

	for bi in 0..<2 {
		hard79 := (bi == 1)
		sum_acc, sum_cost, jumps, jump_tot: [6]i64
		for seed in 9001..<9033 {
			r := GW_Rng{x = u32(seed) * 48271 + (7979 if hard79 else 0)}
			tr: [8]GW_Rule
			tr[0] = GW_Rule{f = {gw_maj_random_k(&r, 5), {}, {}}, k = 1, valid = true}
			tr[1] = GW_Rule{f = {gw_maj_random_k(&r, 5), gw_maj_random_k(&r, 5), {}}, k = 2, valid = true}
			for gw_maj_eq(tr[1].f[0], tr[1].f[1]) { tr[1].f[1] = gw_maj_random_k(&r, 5) }
			tr[2] = mk_3(&r)
			tr[3] = tr[0]
			tr[4] = tr[1]
			k5a := 7 if hard79 else 3
			k5b := 9 if hard79 else 7
			tr[5] = GW_Rule{f = {gw_maj_random_k(&r, k5a), gw_maj_random_k(&r, k5b), {}}, k = 2, valid = true}
			for gw_maj_eq(tr[5].f[0], tr[5].f[1]) { tr[5].f[1] = gw_maj_random_k(&r, k5b) }
			tr[6] = mk_3(&r)
			tr[7] = GW_Rule{f = {gw_maj_random_k(&r, 7), {}, {}}, k = 1, valid = true}

			for e in 0..<8 {
				last: u32 = 0
				for t in 0..<4096 {
					x := gw_rand_x24(&r)
					if (e == 1 || e == 4) && (t & 1) != 0 { x = last ~ 0xFF_FFFF }
					last = x
					g_epX[e][t] = x
					g_epY[e][t] = i8(gw_rule_eval(&tr[e], x))
				}
				for t in 0..<512 {
					x := gw_rand_x24(&r)
					g_teX[e][t] = x
					g_teY[e][t] = i8(gw_rule_eval(&tr[e], x))
				}
			}

			op_r: [8][3]GW_Rule
			op_ta: [8][3]int
			c2_max256, c2_top20_512: [8]int
			for e in 0..<8 {
				m1: [GW_D]i64
				bt256, bt512: GW_BoolTensor12
				gw_bt12_reset(&g_bt12)
				gw_bt3_reset(&g_bt3)
				for t in 0..<4096 {
					x := g_epX[e][t]
					y := int(g_epY[e][t])
					for i in 0..<GW_D {
						xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
						m1[i] += i64(xi * y)
					}
					if t < 256 { gw_bt12_add(&bt256, x, y) }
					if t < 512 { gw_bt12_add(&bt512, x, y) }
					gw_bt12_add(&g_bt12, x, y)
					gw_bt3_add(&g_bt3, x, y)
				}
				mx256: i32 = 0
				for p in 0..<GW_PAIRS {
					av := gw_iabs32(bt256.c2[p])
					if av > mx256 { mx256 = av }
				}
				c2_max256[e] = int(mx256)
				c2_top20_512[e] = int(gw_bt12_top20_c2_energy(&bt512))

				km, _ := gw_infer_width_mf(&m1, k_all[:], 0)
				vv: [GW_D]i8
				op_r[e][0] = GW_Rule{f = {gw_top_k_maj(&m1, km, &vv), {}, {}}, k = 1, valid = true}
				op_ta[e][0] = gw_rule_acc(&op_r[e][0], g_epX[e][:256], g_epY[e][:256], 256)

				pr := gw_discover_2xor(&g_bt12, k_all[:], 0, 2, 16)
				if pr.valid { op_r[e][1] = GW_Rule{f = {pr.a, pr.b, {}}, k = 2, valid = true} }
				op_ta[e][1] = gw_rule_acc(&op_r[e][1], g_epX[e][:256], g_epY[e][:256], 256)

				t3 := gw_discover_3xor(&g_bt3, k5[:], 0, 2, 16)
				if t3.valid { op_r[e][2] = GW_Rule{f = {t3.a, t3.b, t3.c}, k = 3, valid = true} }
				op_ta[e][2] = gw_rule_acc(&op_r[e][2], g_epX[e][:256], g_epY[e][:256], 256)
			}

			for ctrl in 0..<6 {
				shelter: [16]GW_Rule
				sn := 0
				cost: i64 = 0
				acc_ep: i64 = 0
				wins: [2][2]int
				tot_s: [2]int
				for e in 0..<8 {
					best_r: GW_Rule
					best_ta := 5000
					if ctrl < 3 {
						best_r = op_r[e][ctrl]
						cost += i64(costs[ctrl])
					} else {
						if sn > 0 {
							cost += 12
							for i in 0..<sn {
								a := gw_rule_acc(&shelter[i], g_epX[e][:64], g_epY[e][:64], 64)
								if a > best_ta { best_ta = a; best_r = shelter[i] }
							}
						}
						if best_ta < 9500 {
							cost += 24
							if op_ta[e][0] > best_ta { best_ta = op_ta[e][0]; best_r = op_r[e][0] }
							if best_ta < 9500 {
								ord := [2]int{0, 1}
								sig := 0
								if ctrl == 4 {
									cost += 16
									sig = 1 if c2_max256[e] >= 42 else 0
									if wins[sig][1] > wins[sig][0] { ord[0] = 1; ord[1] = 0 }
									if e >= 5 && (wins[sig][0] + wins[sig][1]) > 0 { jump_tot[ctrl] += 1 }
								} else if ctrl == 5 {
									cost += 32
									sig = 1 if c2_top20_512[e] >= 1450 else 0
									if gw_smith_better(wins[sig][1], tot_s[sig], costs[2], wins[sig][0], tot_s[sig], costs[1]) {
										ord[0] = 1; ord[1] = 0
									}
									if e >= 5 && ord[0] == 1 { jump_tot[ctrl] += 1 }
								}
								for k in 0..<2 {
									oi := ord[k]
									cost += i64(costs[oi + 1])
									ta := op_ta[e][oi + 1]
									if ta > best_ta { best_ta = ta; best_r = op_r[e][oi + 1] }
									if ta >= 9500 {
										if ctrl >= 4 { wins[sig][oi] += 1; tot_s[sig] += 1 }
										if ctrl == 4 && e >= 5 && k == 0 && (wins[sig][0] + wins[sig][1]) > 1 { jumps[ctrl] += 1 }
										if ctrl == 5 && e >= 5 && k == 0 && ord[0] == 1 { jumps[ctrl] += 1 }
										break
									}
								}
							}
						}
						if best_r.valid && best_ta >= 9500 {
							dup := false
							for i in 0..<sn { if gw_rule_eq(&shelter[i], &best_r) { dup = true; break } }
							if !dup && sn < 16 { shelter[sn] = best_r; sn += 1 }
						}
					}
					acc_ep += i64(gw_rule_acc(&best_r, g_teX[e][:], g_teY[e][:], 512))
				}
				sum_acc[ctrl] += acc_ep / 8
				sum_cost[ctrl] += cost
			}
		}
		for ctrl in 0..<6 {
			fmt.sbprintf(sb, "exp4_meta,%s,%s,32,%d,%d,0,0,direct_c3_jumps=%d/%d\n",
				bnames[bi], cnames[ctrl], sum_acc[ctrl] / 32, sum_cost[ctrl] / 32, jumps[ctrl], jump_tot[ctrl])
			sum.v3_rows += 1
		}
	}

	// 4d. 24-episode long crossover
	{
		lad_cost, sm_cost, lad_acc, sm_acc, sm_jumps, sm_jtot, sm_wrong_j: i64
		for seed in 9501..<9533 {
			r := GW_Rng{x = u32(seed) * 99991}
			wins: [2][2]int
			tot_s: [2]int
			for e in 0..<24 {
				is_3xor := (e % 2 == 0) if e < 20 else (e == 22)
				tr: GW_Rule
				if is_3xor {
					tr = mk_3(&r)
				} else {
					tr = GW_Rule{f = {gw_maj_random_k(&r, 3), gw_maj_random_k(&r, 7), {}}, k = 2, valid = true}
					for gw_maj_eq(tr.f[0], tr.f[1]) { tr.f[1] = gw_maj_random_k(&r, 7) }
				}
				gw_bt12_reset(&g_bt12)
				for _ in 0..<512 {
					x := gw_rand_x24(&r)
					gw_bt12_add(&g_bt12, x, gw_rule_eval(&tr, x))
				}
				sig := 1 if gw_bt12_top20_c2_energy(&g_bt12) >= 1350 else 0
				lad_cost += (276 + 2024) if is_3xor else 276
				lad_acc += 10000
				sm_cost += 32
				jump := gw_smith_better(wins[sig][1], tot_s[sig], 2024, wins[sig][0], tot_s[sig], 276)
				if jump {
					sm_jtot += 1
					if is_3xor { sm_cost += 2024; sm_jumps += 1; wins[sig][1] += 1; tot_s[sig] += 1 }
					else { sm_cost += 2024 + 276; sm_wrong_j += 1; wins[sig][0] += 1; tot_s[sig] += 1 }
				} else {
					if !is_3xor { sm_cost += 276; wins[sig][0] += 1; tot_s[sig] += 1 }
					else { sm_cost += 276 + 2024; wins[sig][1] += 1; tot_s[sig] += 1 }
				}
				sm_acc += 10000
			}
		}
		fmt.sbprintf(sb, "exp4_meta,long_24ep_crossover,fixed_ladder,32,%d,%d,0,0,direct_c3_jumps=0/0\n",
			lad_acc / (32 * 24), lad_cost / 32)
		fmt.sbprintf(sb, "exp4_meta,long_24ep_crossover,smith_rule_512top20,32,%d,%d,0,0,direct_c3_jumps=%d/%d_wrong=%d\n",
			sm_acc / (32 * 24), sm_cost / 32, sm_jumps, sm_jtot, sm_wrong_j)
		sum.v3_rows += 2
	}
}

@(private)
gw_v3_suite5_myne_and_v2_shelter :: proc(sb: ^strings.Builder, sum: ^GW_Run_Summary) {
	// 5a. Spot-check blindspot
	{
		spot_missed, surp_det, hb_det, poll_det := 0, 0, 0, 0
		surp_ticks, hb_ticks, poll_ticks, surp_stale, hb_stale, poll_stale, poll_q: i64
		for seed in 11001..<11033 {
			r := GW_Rng{x = u32(seed) * 2654435761}
			a, b: GW_Pool
			gw_pool_init(&a, &r)
			p: GW_Program
			gw_program_init(&p, &r, false, 0)
			p_mut := p
			x0 := gw_rand_x24(&r)
			h0: u32 = 0
			for i in 0..<GW_N { h0 |= u32(gw_maj_eval_bit(a.f[i], x0)) << uint(i) }
			key0 := int(((h0 >> uint(p.g[0].a)) & 1) | (((h0 >> uint(p.g[0].b)) & 1) << 1) | (((h0 >> uint(p.g[0].c)) & 1) << 2))
			bad_row := (key0 + 1 + gw_rng_pick(&r, 7)) & 7
			p_mut.g[0].tab[bad_row] = u8((int(p.g[0].tab[bad_row]) + 1 + gw_rng_pick(&r, 3)) & 3)
			if gw_program_label(&p, x0, &a, &b, 0) == gw_program_label(&p_mut, x0, &a, &b, 0) { spot_missed += 1 }
			sd, hd, pd := -1, -1, -1
			s_st, h_st, p_st := 0, 0, 0
			for t in 1..=1024 {
				xt := gw_rand_x24(&r)
				yt_true := gw_program_label(&p_mut, xt, &a, &b, 0)
				yt_old := gw_program_label(&p, xt, &a, &b, 0)
				diff := (yt_true != yt_old)
				if sd < 0 && diff { sd = t; s_st += 1 }
				if hd < 0 {
					if diff { hd = t; h_st += 1 }
					else if (t % 16) == 0 && gw_rng_pick(&r, 8) == bad_row { hd = t }
				}
				if pd < 0 {
					poll_q += 1
					if diff { pd = t; p_st += 1 }
					else if ((t - 1) & 7) == bad_row { pd = t }
				}
				if sd > 0 && hd > 0 && pd > 0 { break }
			}
			if sd > 0 { surp_det += 1; surp_ticks += i64(sd); surp_stale += i64(s_st) }
			if hd > 0 { hb_det += 1; hb_ticks += i64(hd); hb_stale += i64(h_st) }
			if pd > 0 { poll_det += 1; poll_ticks += i64(pd); poll_stale += i64(p_st) }
		}
		fmt.sbprintf(sb, "exp5_myne_audit,single_row_non_h_mutation,spot_check_h0,32,0,%d,0,0,missed=%d/32\n", spot_missed, spot_missed)
		fmt.sbprintf(sb, "exp5_myne_audit,single_row_non_h_mutation,audit_surprise,32,%d,0,%d,0,stale=%d\n", surp_det, surp_ticks / 32, surp_stale)
		fmt.sbprintf(sb, "exp5_myne_audit,single_row_non_h_mutation,audit_hb16,32,%d,0,%d,0,stale=%d\n", hb_det, hb_ticks / 32, hb_stale)
		fmt.sbprintf(sb, "exp5_myne_audit,single_row_non_h_mutation,audit_poll_rr,32,%d,0,%d,0,stale=%d_probes=%d\n", poll_det, poll_ticks / 32, poll_stale, poll_q)
		sum.v3_rows += 4
	}

	// 5b. Dual-layer gauge swap P' = P o G^-1, h' = G o h
	{
		ext_diffs, int_h_diffs, int_p_diffs := 0, 0, 0
		for seed in 11101..<11133 {
			r := GW_Rng{x = u32(seed) * 999983}
			p: GW_Program
			gw_program_init(&p, &r, true, 0)
			perm, flip: [GW_N]int
			for i in 0..<GW_N { perm[i] = i; flip[i] = gw_rng_pick(&r, 2) }
			gw_rng_shuffle_int(&r, perm[:])
			pm: GW_Program
			for j in 0..<GW_L {
				oa := int(p.g[j].a); ob := int(p.g[j].b); oc := int(p.g[j].c)
				pm.g[j].a = u8(perm[oa]); pm.g[j].b = u8(perm[ob]); pm.g[j].c = u8(perm[oc])
				for z in 0..<8 {
					orig_z := (z ~ (flip[oa] | (flip[ob] << 1) | (flip[oc] << 2))) & 7
					pm.g[j].tab[z] = p.g[j].tab[orig_z]
				}
			}
			for h in u32(0)..<4096 {
				hg: u32 = 0
				for i in 0..<GW_N { hg |= (((h >> uint(i)) & 1) ~ u32(flip[i])) << uint(perm[i]) }
				if hg != h { int_h_diffs += 1 }
				y1, y2, y_p: u32
				for j in 0..<GW_L {
					y1 |= u32(gw_gate_eval(&p.g[j], h)) << uint(2 * j)
					y2 |= u32(gw_gate_eval(&pm.g[j], hg)) << uint(2 * j)
					y_p |= u32(gw_gate_eval(&pm.g[j], h)) << uint(2 * j)
				}
				if y1 != y2 { ext_diffs += 1 }
				if y1 != y_p { int_p_diffs += 1 }
			}
		}
		assert(ext_diffs == 0)
		sum.gauge_swap_ext_diffs = ext_diffs
		fmt.sbprintf(sb, "exp5_gauge_swap,dual_layer_G_inv_G,exhaustive_4096x32,32,0,0,%d,0,h_diff=%d_p_diff=%d\n",
			ext_diffs, int_h_diffs, int_p_diffs)
		sum.v3_rows += 1

		gr, gok := gw_ocellus_compare_gauge_pair(
			0x6A09_E667, 10000, 10000,
			0xBB67_AE85, 10000, 10000,
			Causal_Stamp{source_epoch = 4096, available_epoch = 4096, origin_root = 0x6A06_E001},
			0, 4096,
		)
		sum.ocellus.gauge_swap_tie_confirmed = gok && gr.identity == .Confirmed_Tie && gr.belnap == .True
		gw_push_ocellus(&sum.ocellus, gr)
	}

	// 5c. Wrong balance prior vs balance-free
	{
		cls_names := [4]string{"balanced", "unbalanced", "skewed_4211", "constant"}
		cls_tk := [4]int{0, 1, 2, 5}
		tc := 0
		for a in 0..<12 {
			for b in (a + 1)..<12 {
				for c in (b + 1)..<12 {
					g_ts[tc] = GW_Triple{i = u8(a), j = u8(b), k = u8(c)}
					tc += 1
				}
			}
		}
		fact := [9]int{1, 1, 2, 6, 24, 120, 720, 5040, 40320}
		for ci in 0..<4 {
			for bi in 0..<2 {
				bal := (bi == 0)
				ag_tot, bad_ag, miss_flag: i64
				for seed in 11201..<11233 {
					r := GW_Rng{x = u32(seed) * 65537 + u32(ci) * 101}
					p: GW_Program
					gw_program_init(&p, &r, false, cls_tk[ci])
					g_hrows = {}
					g_hloss = {}
					for _ in 0..<64 {
						h := gw_rng_next(&r) & 4095
						y: u32 = 0
						for j in 0..<GW_L { y |= u32(gw_gate_eval(&p.g[j], h)) << uint(2 * j) }
						for j in 0..<GW_L {
							mass, votes: [4]int
							best := 10000
							unk := 0
							for k in 0..<tc {
								rk := gw_triple_key(&g_ts[k], h)
								e := int(g_hloss[j][k])
								if bal && e == 0 {
									left := [4]int{2, 2, 2, 2}
									missing := 8
									for rr in 0..<8 {
										nib := (g_hrows[j][k] >> uint(4 * rr)) & 0xF
										if (nib & 4) != 0 { left[int(nib & 3)] -= 1; missing -= 1 }
									}
									okb := true
									pairs := 0
									for z in left {
										if z < 0 { okb = false }
										if z == 2 { pairs += 1 }
									}
									if okb {
										possible := fact[missing] >> uint(pairs)
										nibr := (g_hrows[j][k] >> uint(4 * rk)) & 0xF
										if (nibr & 4) != 0 {
											mass[int(nibr & 3)] += possible
										} else {
											for i in 0..<4 { mass[i] += (possible * left[i]) / missing }
										}
									}
								}
								if e < best { best = e; votes = {}; unk = 0 }
								if e == best {
									nib := (g_hrows[j][k] >> uint(4 * rk)) & 0xF
									if (nib & 4) != 0 { votes[int(nib & 3)] += 1 } else { unk += 1 }
								}
							}
							tot := mass[0] + mass[1] + mass[2] + mass[3]
							if tot != 0 { votes = mass; unk = 0 }
							nz := 0
							pick := 0
							for i in 0..<4 {
								if votes[i] != 0 { nz += 1 }
								if votes[i] > votes[pick] { pick = i }
							}
							yj := int((y >> uint(2 * j)) & 3)
							agreed := ((!bal || tot != 0) && best == 0 && unk == 0 && nz == 1)
							if best > 0 || (bal && tot == 0) { miss_flag += 1 }
							if agreed { ag_tot += 2; bad_ag += i64(gw_pop32(u32(pick ~ yj))) }
						}
						for j in 0..<GW_L {
							yj := int((y >> uint(2 * j)) & 3)
							for k in 0..<tc {
								rk := gw_triple_key(&g_ts[k], h)
								nib := (g_hrows[j][k] >> uint(4 * rk)) & 0xF
								if (nib & 4) == 0 {
									g_hrows[j][k] = (g_hrows[j][k] & ~(u32(0xF) << uint(4 * rk))) | (u32((yj & 3) | 4) << uint(4 * rk))
								} else if int(nib & 3) != yj && g_hloss[j][k] < 255 {
									g_hloss[j][k] += 1
								}
							}
						}
					}
				}
				fmt.sbprintf(sb, "exp5_balance,%s,%s,32,%d,%d,0,0,missing_hyp_flags=%d\n",
					cls_names[ci], "balanced_prior" if bal else "balance_free", bad_ag, ag_tot, miss_flag)
				sum.v3_rows += 1
			}
		}
	}

	// 5d & 5e. V2 CoCrystalV2 Shelter Policy (Lacey's A_i(t) vs R_i(t) ask!)
	mk_p :: proc "contextless" (r: ^GW_Rng) -> GW_PlaneV2 {
		p: GW_PlaneV2
		idx: [GW_D]int
		for i in 0..<GW_D { idx[i] = i }
		gw_rng_shuffle_v2_int(r, idx[:])
		for k in 0..<5 { p.w[idx[k]] = i16(2 * gw_rng_pick(r, 2) - 1) }
		return p
	}
	V2Plant :: struct {
		w: [GW_L][3]u8,
		t: [GW_L][8]u8,
	}
	mk_plant :: proc "contextless" (r: ^GW_Rng) -> V2Plant {
		pl: V2Plant
		perm: [12]int
		for j in 0..<GW_L {
			for i in 0..<12 { perm[i] = i }
			gw_rng_shuffle_v2_int(r, perm[:])
			a := perm[0]; b := perm[1]; c := perm[2]
			if a > b { a, b = b, a }
			if b > c { b, c = c, b }
			if a > b { a, b = b, a }
			pl.w[j] = [3]u8{u8(a), u8(b), u8(c)}
			for i in 0..<8 { pl.t[j][i] = u8(i & 3) }
			gw_rng_shuffle_v2_u8(r, pl.t[j][:])
		}
		return pl
	}
	eval_plant :: proc "contextless" (pl: ^V2Plant, h: u32) -> u32 {
		y: u32 = 0
		for j in 0..<GW_L {
			idx := ((h >> uint(pl.w[j][0])) & 1) |
			       (((h >> uint(pl.w[j][1])) & 1) << 1) |
			       (((h >> uint(pl.w[j][2])) & 1) << 2)
			y |= u32(pl.t[j][idx]) << uint(2 * j)
		}
		return y
	}

	// 5d
	{
		mnames := [3]string{"v2_always_reuse", "v2_suppress_discard", "v2_shelter_retain"}
		ab_f32, ab_all, c_f64, c_all, lin_c_ab, lin_c_c, disc_cnt: [3]i64
		ab_w_ret, ab_w_dis, c_w_ret, c_w_dis: [32]int
		for seed in 1201..<1233 {
			r := GW_Rng{x = u32(seed) * 2654435761}
			tA, tB, tC: [12]GW_PlaneV2
			for i in 0..<12 { tA[i] = mk_p(&r); tB[i] = mk_p(&r); tC[i] = mk_p(&r) }
			p0 := mk_plant(&r)
			for t in 0..<800 {
				for j in 0..<GW_D { g_v2_Xb[t][j] = i8(2 * gw_rng_pick(&r, 2) - 1) }
				z: u32 = 0
				for i in 0..<12 { if gw_pv2_predict(&tA[i], &g_v2_Xb[t]) != 0 { z |= u32(1) << uint(i) } }
				g_v2_Yb[t] = eval_plant(&p0, z)
			}
			gw_cc2_fit(&g_v2_base, g_v2_Xb[:], g_v2_Yb[:], 800, g_v2_Hb[:], &g_v2_x2s, true, true, 6)
			M := g_v2_base.m_units
			for ep in 0..<4 {
				for t in 0..<768 {
					for j in 0..<GW_D { g_v2_eX[ep][t][j] = i8(2 * gw_rng_pick(&r, 2) - 1) }
					z: u32 = 0
					for i in 0..<12 {
						tp := &tA[i]
						if ep == 1 { tp = &tB[i] }
						else if ep == 2 { tp = &tB[i] if (i & 1) != 0 else &tA[i] }
						else if ep == 3 { tp = &tC[i] }
						if gw_pv2_predict(tp, &g_v2_eX[ep][t]) != 0 { z |= u32(1) << uint(i) }
					}
					g_v2_eY[ep][t] = eval_plant(&p0, z)
				}
			}
			for pol in 0..<3 {
				for i in 0..<M { gw_v2bs_init(&g_v2_banks[i], g_v2_base.pool[i]) }
				timer := 0
				for ep in 0..<4 {
					lw: [20][GW_D]i16
					errD, errL := 0, 0
					ep_ab_f, ep_ab_a, ep_c_f, ep_c_a := 0, 0, 0, 0
					for t in 0..<768 {
						xt := &g_v2_eX[ep][t]
						yt := g_v2_eY[ep][t]
						hm: GW_V2_HMask
						for i in 0..<M { if gw_v2bs_predict(&g_v2_banks[i], xt) != 0 { gw_v2_hm_set(&hm, i) } }
						pred := gw_lc_predict(&g_v2_base.circ, &hm)
						if pol >= 1 && t < 256 {
							lp: u32 = 0
							for b in 0..<20 {
								z := 0
								for k in 0..<GW_D { z += int(lw[b][k]) * int(xt[k]) }
								if z > 0 { lp |= u32(1) << uint(b) }
								tg := 1 if ((yt >> uint(b)) & 1) != 0 else -1
								if z * tg < 12 {
									for k in 0..<GW_D { lw[b][k] = i16(int(lw[b][k]) + tg * int(xt[k])) }
								}
							}
							proxy := (t >= 32 && errD > 7 * t && errL + 8 < errD)
							errD += gw_pop32(pred ~ yt)
							errL += gw_pop32(lp ~ yt)
							if proxy {
								pred = lp
								if ep == 2 { lin_c_ab[pol] += 1 }
								if ep == 3 { lin_c_c[pol] += 1 }
							}
							if pol == 1 && t == 192 && errD > 7 * 193 {
								for i in 0..<M { gw_v2bs_discard_dormant(&g_v2_banks[i]) }
								disc_cnt[pol] += 1
							}
						}
						eb := gw_pop32(pred ~ yt)
						if ep == 2 { ep_ab_a += eb; if t < 32 { ep_ab_f += eb } }
						if ep == 3 { ep_c_a += eb; if t < 64 { ep_c_f += eb } }
						km, kv: GW_V2_HMask
						if !gw_lc_infer_preimage_up(&g_v2_base.circ, yt, M, &km, &kv) { continue }
						fast := false
						if timer != 0 {
							timer -= 1
							fast = true
						} else {
							nb := 0
							for i in 0..<M {
								if g_v2_banks[i].sealed[g_v2_banks[i].chosen] && gw_v2_hm_get(&km, i) && (gw_v2_hm_get(&hm, i) != gw_v2_hm_get(&kv, i)) {
									nb += 1
								}
							}
							if nb >= 3 {
								timer = 11; fast = true
								for i in 0..<M {
									g_v2_banks[i].pending = {}
									g_v2_banks[i].err = {}
								}
							}
						}
						for i in 0..<M {
							if gw_v2_hm_get(&km, i) {
								gw_v2bs_update(&g_v2_banks[i], xt, 1 if gw_v2_hm_get(&kv, i) else 0, fast)
							}
						}
					}
					if ep == 2 {
						ab_f32[pol] += i64(ep_ab_f); ab_all[pol] += i64(ep_ab_a)
						if pol == 1 { ab_w_dis[seed - 1201] = ep_ab_f }
						if pol == 2 { ab_w_ret[seed - 1201] = ep_ab_f }
					}
					if ep == 3 {
						c_f64[pol] += i64(ep_c_f); c_all[pol] += i64(ep_c_a)
						if pol == 1 { c_w_dis[seed - 1201] = ep_c_a }
						if pol == 2 { c_w_ret[seed - 1201] = ep_c_a }
					}
				}
			}
		}
		ab_rw, ab_rt, ab_rl, c_rw, c_rt, c_rl := 0, 0, 0, 0, 0, 0
		for i in 0..<32 {
			if ab_w_ret[i] < ab_w_dis[i] { ab_rw += 1 } else if ab_w_ret[i] == ab_w_dis[i] { ab_rt += 1 } else { ab_rl += 1 }
			if c_w_ret[i] < c_w_dis[i] { c_rw += 1 } else if c_w_ret[i] == c_w_dis[i] { c_rt += 1 } else { c_rl += 1 }
		}
		for pol in 0..<3 {
			fmt.sbprintf(sb, "exp5_v2_shelter,AB_and_newSkills,%s,32,ab_f32=%d,ab_all=%d,c_f64=%d,c_all=%d,linAB=%d_linC=%d_disc=%d_retVsDiscAB=%d/%d/%d_C=%d/%d/%d\n",
				mnames[pol],
				gw_pct_err(ab_f32[pol], 32 * 32 * 20), gw_pct_err(ab_all[pol], 32 * 768 * 20),
				gw_pct_err(c_f64[pol], 32 * 64 * 20), gw_pct_err(c_all[pol], 32 * 768 * 20),
				lin_c_ab[pol], lin_c_c[pol], disc_cnt[pol],
				ab_rw, ab_rt, ab_rl, c_rw, c_rt, c_rl)
			sum.v3_rows += 1
		}
	}

	// 5e. Forced discard after Ep1 B vs shelter keep A
	{
		f_ab_f32, f_ab_all, f_c_all: [2]i64
		f_w_ret, f_w_dis, fc_ret, fc_dis: [32]int
		for seed in 1251..<1283 {
			r := GW_Rng{x = u32(seed) * 2654435761}
			tA, tB, tC: [12]GW_PlaneV2
			for i in 0..<12 { tA[i] = mk_p(&r); tB[i] = mk_p(&r); tC[i] = mk_p(&r) }
			p0 := mk_plant(&r)
			for t in 0..<800 {
				for j in 0..<GW_D { g_v2_Xb[t][j] = i8(2 * gw_rng_pick(&r, 2) - 1) }
				z: u32 = 0
				for i in 0..<12 { if gw_pv2_predict(&tA[i], &g_v2_Xb[t]) != 0 { z |= u32(1) << uint(i) } }
				g_v2_Yb[t] = eval_plant(&p0, z)
			}
			gw_cc2_fit(&g_v2_base, g_v2_Xb[:], g_v2_Yb[:], 800, g_v2_Hb[:], &g_v2_x2s, true, true, 6)
			M := g_v2_base.m_units
			for ep in 0..<4 {
				for t in 0..<768 {
					for j in 0..<GW_D { g_v2_eX[ep][t][j] = i8(2 * gw_rng_pick(&r, 2) - 1) }
					z: u32 = 0
					for i in 0..<12 {
						tp := &tA[i]
						if ep == 1 { tp = &tB[i] }
						else if ep == 2 { tp = &tB[i] if (i & 1) != 0 else &tA[i] }
						else if ep == 3 { tp = &tC[i] }
						if gw_pv2_predict(tp, &g_v2_eX[ep][t]) != 0 { z |= u32(1) << uint(i) }
					}
					g_v2_eY[ep][t] = eval_plant(&p0, z)
				}
			}
			for pol in 0..<2 {
				for i in 0..<M { gw_v2bs_init(&g_v2_banks[i], g_v2_base.pool[i]) }
				timer := 0
				for ep in 0..<4 {
					e_ab_f, e_ab_a, e_c_a := 0, 0, 0
					for t in 0..<768 {
						xt := &g_v2_eX[ep][t]
						yt := g_v2_eY[ep][t]
						hm: GW_V2_HMask
						for i in 0..<M { if gw_v2bs_predict(&g_v2_banks[i], xt) != 0 { gw_v2_hm_set(&hm, i) } }
						pred := gw_lc_predict(&g_v2_base.circ, &hm)
						eb := gw_pop32(pred ~ yt)
						if ep == 2 { e_ab_a += eb; if t < 32 { e_ab_f += eb } }
						if ep == 3 { e_c_a += eb }
						km, kv: GW_V2_HMask
						if !gw_lc_infer_preimage_up(&g_v2_base.circ, yt, M, &km, &kv) { continue }
						fast := false
						if timer != 0 {
							timer -= 1; fast = true
						} else {
							nb := 0
							for i in 0..<M {
								if g_v2_banks[i].sealed[g_v2_banks[i].chosen] && gw_v2_hm_get(&km, i) && (gw_v2_hm_get(&hm, i) != gw_v2_hm_get(&kv, i)) {
									nb += 1
								}
							}
							if nb >= 3 {
								timer = 11; fast = true
								for i in 0..<M {
									g_v2_banks[i].pending = {}
									g_v2_banks[i].err = {}
								}
							}
						}
						for i in 0..<M {
							if gw_v2_hm_get(&km, i) {
								gw_v2bs_update(&g_v2_banks[i], xt, 1 if gw_v2_hm_get(&kv, i) else 0, fast)
							}
						}
					}
					if pol == 0 && ep == 1 {
						for i in 0..<M { gw_v2bs_discard_dormant(&g_v2_banks[i]) }
					}
					if ep == 2 {
						f_ab_f32[pol] += i64(e_ab_f); f_ab_all[pol] += i64(e_ab_a)
						if pol == 0 { f_w_dis[seed - 1251] = e_ab_f } else { f_w_ret[seed - 1251] = e_ab_f }
					}
					if ep == 3 {
						f_c_all[pol] += i64(e_c_a)
						if pol == 0 { fc_dis[seed - 1251] = e_c_a } else { fc_ret[seed - 1251] = e_c_a }
					}
				}
			}
		}
		fw, ft, fl, cw, ct, cl := 0, 0, 0, 0, 0, 0
		for i in 0..<32 {
			if f_w_ret[i] < f_w_dis[i] { fw += 1 } else if f_w_ret[i] == f_w_dis[i] { ft += 1 } else { fl += 1 }
			if fc_ret[i] < fc_dis[i] { cw += 1 } else if fc_ret[i] == fc_dis[i] { ct += 1 } else { cl += 1 }
		}
		fmt.sbprintf(sb, "exp5_v2_shelter_forced,discard_after_B_vs_keep,v2_discard_after_B,32,ab_f32=%d,ab_all=%d,c_all=%d,0,retVsDiscAB=%d/%d/%d_C=%d/%d/%d\n",
			gw_pct_err(f_ab_f32[0], 32 * 32 * 20), gw_pct_err(f_ab_all[0], 32 * 768 * 20), gw_pct_err(f_c_all[0], 32 * 768 * 20), fw, ft, fl, cw, ct, cl)
		fmt.sbprintf(sb, "exp5_v2_shelter_forced,discard_after_B_vs_keep,v2_shelter_keep_A,32,ab_f32=%d,ab_all=%d,c_all=%d,0,retVsDiscAB=%d/%d/%d_C=%d/%d/%d\n",
			gw_pct_err(f_ab_f32[1], 32 * 32 * 20), gw_pct_err(f_ab_all[1], 32 * 768 * 20), gw_pct_err(f_c_all[1], 32 * 768 * 20), fw, ft, fl, cw, ct, cl)
		sum.v3_rows += 2
	}
}

// ============================================================================
// Glasswing v4 Suites 1..5 (exact parity to run_v4_beyond.cpp)
// ============================================================================

@(private)
gw_v4_suite1_4xor :: proc(sb: ^strings.Builder, sum: ^GW_Run_Summary) {
	strings.write_string(sb, "suite,regime,method,n_seeds,c1,c2,c3,c4,notes\n")
	tags := [5]string{"4xor_disj_k3_T4096", "4xor_disj_k3_T8192", "4xor_ov1_k3_T8192", "4xor_ov1_k3_T8192", "4xor_disj_k5_T8192"}
	kws  := [5]int{3, 3, 3, 3, 5}
	ovs  := [5]int{0, 0, 1, 1, 0}
	ts   := [5]int{4096, 8192, 8192, 8192, 8192}
	crs  := [5]bool{false, false, false, true, false}
	for ci in 0..<5 {
		k_w := kws[ci]; ov := ovs[ci]; T_tr := ts[ci]; use_c2 := crs[ci]
		exact, full100, sum_x := 0, 0, 0
		min_x := 10000
		for seed in 4001..<4017 {
			r := GW_Rng{x = u32(seed) * 2654435761 + u32(k_w * 97 + ov * 13)}
			p: [GW_D]int
			for i in 0..<GW_D { p[i] = i }
			gw_rng_shuffle_int(&r, p[:])
			fa :: proc "contextless" (rr: ^GW_Rng, arr: []int) -> GW_Maj {
				m: GW_Maj
				for idx in arr { m.mask |= u32(1) << uint(idx) }
				m.sgn = gw_rng_next(rr) & m.mask
				gw_maj_fix(&m)
				return m
			}
			z: [4]GW_Maj
			if ov == 0 {
				for m in 0..<4 { z[m] = fa(&r, p[m * k_w:(m + 1) * k_w]) }
			} else {
				s1: [5]int
				s1[0] = p[0]
				for i in 1..<k_w { s1[i] = p[k_w + i - 1] }
				z[0] = fa(&r, p[0:k_w])
				z[1] = fa(&r, s1[:k_w])
				z[2] = fa(&r, p[2 * k_w - 1:3 * k_w - 1])
				z[3] = fa(&r, p[3 * k_w - 1:4 * k_w - 1])
			}
			gw_sort_maj_slice(z[:])
			gw_bt4_reset(&g_bt4)
			for _ in 0..<T_tr {
				x := gw_rand_x24(&r)
				gw_bt4_add(&g_bt4, x, gw_eval_maj_k_pm1(x, z[:]))
			}
			for t in 0..<1000 {
				x := gw_rand_x24(&r)
				g_X[t] = x
				g_y[t] = i8(gw_eval_maj_k_pm1(x, z[:]))
			}
			qr := gw_discover_4xor(&g_bt4, k_w, use_c2, 20)
			ok := 500
			if qr.valid {
				ag := 0
				for t in 0..<1000 {
					if gw_eval_maj_k_pm1(g_X[t], qr.f[:]) == int(g_y[t]) { ag += 1 }
				}
				ok = ag if ag >= 1000 - ag else 1000 - ag
				if gw_maj_eq(qr.f[0], z[0]) && gw_maj_eq(qr.f[1], z[1]) && gw_maj_eq(qr.f[2], z[2]) && gw_maj_eq(qr.f[3], z[3]) {
					exact += 1
				}
			}
			ax := ok * 10
			sum_x += ax
			if ax < min_x { min_x = ax }
			if ok == 1000 { full100 += 1 }
		}
		if ci == 0 { sum.v4_4xor_disj_exact = exact }
		fmt.sbprintf(sb, "v4_4xor,%s,%s,16,%d,%d,%d,%d,T=%d_bytes=%d\n",
			tags[ci], "C4_anti_c2cross" if use_c2 else "C4_off_only",
			exact, full100, sum_x / 16, min_x, T_tr, size_of(GW_BoolTensor4))
		sum.v4_rows += 1
	}

	// Peeled 4-XOR (5,5,5,5) -> C3
	{
		k5 := [1]int{5}
		exact, full100, sum_x := 0, 0, 0
		min_x := 10000
		for seed in 4201..<4217 {
			r := GW_Rng{x = u32(seed) * 99991}
			p: [GW_D]int
			for i in 0..<GW_D { p[i] = i }
			gw_rng_shuffle_int(&r, p[:])
			z: [4]GW_Maj
			for m in 0..<4 {
				for i in 0..<5 { z[m].mask |= u32(1) << uint(p[m * 5 + i]) }
				z[m].sgn = gw_rng_next(&r) & z[m].mask
				gw_maj_fix(&z[m])
			}
			gw_bt3_reset(&g_bt3)
			for _ in 0..<4096 {
				x := gw_rand_x24(&r)
				y4 := gw_eval_maj_k_pm1(x, z[:])
				gw_bt3_add(&g_bt3, x, y4 * gw_maj_eval_pm1(z[0], x))
			}
			tr := gw_discover_3xor(&g_bt3, k5[:], 0, 2, 24)
			rem := [3]GW_Maj{z[1], z[2], z[3]}
			gw_sort_maj_slice(rem[:])
			ok := 500
			if tr.valid {
				tr_arr := [3]GW_Maj{tr.a, tr.b, tr.c}
				ag := 0
				for _ in 0..<1000 {
					x := gw_rand_x24(&r)
					if gw_eval_maj_k_pm1(x, tr_arr[:]) == gw_eval_maj_k_pm1(x, rem[:]) { ag += 1 }
				}
				ok = ag if ag >= 1000 - ag else 1000 - ag
				if gw_maj_eq(tr.a, rem[0]) && gw_maj_eq(tr.b, rem[1]) && gw_maj_eq(tr.c, rem[2]) { exact += 1 }
			}
			ax := ok * 10
			sum_x += ax
			if ax < min_x { min_x = ax }
			if ok == 1000 { full100 += 1 }
		}
		fmt.sbprintf(sb, "v4_4xor,4xor_k5_peeled_to_3xor,anti_collapse_C3,16,%d,%d,%d,%d,T=4096_bytes=%d\n",
			exact, full100, sum_x / 16, min_x, size_of(GW_BoolTensor3))
		sum.v4_rows += 1
	}
}

@(private)
gw_v4_suite2_nonmaj_lut :: proc(sb: ^strings.Builder, sum: ^GW_Run_Summary) {
	k_all := [5]int{1, 3, 5, 7, 9}
	fnames := [7]string{"AND_3", "OR_3", "MUX_3_sab", "DNF_ab_or_cd", "even_maj_4", "skew_ltf_321mm", "skew_ltf_21111"}
	eval_fn :: proc "contextless" (fk: int, x: u32, p: ^[GW_D]int, s: ^[6]int) -> int {
		b :: #force_inline proc "contextless" (i: int, x: u32, p: ^[GW_D]int, s: ^[6]int) -> int {
			v := 1 if ((x >> uint(p[i])) & 1) != 0 else -1
			return v * s[i]
		}
		switch fk {
		case 0: return 1 if (b(0, x, p, s) > 0 && b(1, x, p, s) > 0 && b(2, x, p, s) > 0) else -1
		case 1: return 1 if (b(0, x, p, s) > 0 || b(1, x, p, s) > 0 || b(2, x, p, s) > 0) else -1
		case 2: return b(1, x, p, s) if b(0, x, p, s) > 0 else b(2, x, p, s)
		case 3: return 1 if ((b(0, x, p, s) > 0 && b(1, x, p, s) > 0) || (b(2, x, p, s) > 0 && b(3, x, p, s) > 0)) else -1
		case 4: return 1 if (b(0, x, p, s) + b(1, x, p, s) + b(2, x, p, s) + b(3, x, p, s) >= 0) else -1
		case 5: return 1 if (3*b(0, x, p, s) + 2*b(1, x, p, s) + b(2, x, p, s) - b(3, x, p, s) - b(4, x, p, s) >= 0) else -1
		case:   return 1 if (2*b(0, x, p, s) + b(1, x, p, s) + b(2, x, p, s) + b(3, x, p, s) + b(4, x, p, s) >= 0) else -1
		}
	}
	tot_full := 0
	for fk in 0..<7 {
		sum_maj, sum_lin, sum_lut, full_lut, k_eff_sum := 0, 0, 0, 0, 0
		min_lut := 10000
		for seed in 4501..<4533 {
			r := GW_Rng{x = u32(seed) * 775729 + u32(fk) * 4099}
			p: [GW_D]int
			for i in 0..<GW_D { p[i] = i }
			gw_rng_shuffle_int(&r, p[:])
			s: [6]int
			for i in 0..<6 { s[i] = 2 * gw_rng_pick(&r, 2) - 1 }
			gw_bt12_reset(&g_bt12)
			lw: [GW_D]i16
			for _ in 0..<1024 {
				x := gw_rand_x24(&r)
				y := eval_fn(fk, x, &p, &s)
				gw_bt12_add(&g_bt12, x, y)
				z := 0
				for i in 0..<GW_D {
					xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
					z += int(lw[i]) * xi
				}
				if z * y <= 0 || gw_iabs32(i32(z)) < 4 {
					for i in 0..<GW_D {
						xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
						lw[i] = i16(int(lw[i]) + y * xi)
					}
				}
			}
			m1_64: [GW_D]i64
			for i in 0..<GW_D { m1_64[i] = i64(g_bt12.m1[i]) }
			kh, _ := gw_infer_width_mf(&m1_64, k_all[:], 0)
			vv: [GW_D]i8
			mh := gw_top_k_maj(&m1_64, kh, &vv)
			vars: [6]u8
			gw_lut6_propose_support(&g_bt12, 6, &vars)
			lut: GW_SupportLut6
			gw_lut6_init_support(&lut, vars[:], 6)
			for _ in 0..<1024 {
				x := gw_rand_x24(&r)
				gw_lut6_observe(&lut, x, eval_fn(fk, x, &p, &s))
			}
			gw_lut6_prune_irrelevant(&lut)
			k_eff_sum += int(lut.k)
			ag_m, ag_l, ag_u := 0, 0, 0
			for _ in 0..<1000 {
				x := gw_rand_x24(&r)
				y := eval_fn(fk, x, &p, &s)
				if gw_maj_eval_pm1(mh, x) == y { ag_m += 1 }
				z := 0
				for i in 0..<GW_D {
					xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
					z += int(lw[i]) * xi
				}
				if (1 if z >= 0 else -1) == y { ag_l += 1 }
				if gw_lut6_eval_pm1(&lut, x) == y { ag_u += 1 }
			}
			am := (ag_m if ag_m >= 1000 - ag_m else 1000 - ag_m) * 10
			sum_maj += am
			sum_lin += ag_l * 10
			sum_lut += ag_u * 10
			if ag_u * 10 < min_lut { min_lut = ag_u * 10 }
			if ag_u == 1000 { full_lut += 1 }
		}
		tot_full += full_lut
		fmt.sbprintf(sb, "v4_nonmaj_lut,%s,maj_vs_lin_vs_lut6,32,%d,%d,%d,%d,maj=%d_lin=%d_keff_x10=%d\n",
			fnames[fk], full_lut, full_lut, sum_lut / 32, min_lut, sum_maj / 32, sum_lin / 32, (k_eff_sum * 10) / 32)
		sum.v4_rows += 1
	}
	sum.v4_lut6_all_full = tot_full
}

@(private)
gw_v4_suite3_tinywing :: proc(sb: ^strings.Builder, sum: ^GW_Run_Summary) {
	// 5,000 leakage checks on TinyWing
	{
		gw_tw_reset(&g_tw_a, true, true, true, true)
		r := GW_Rng{x = 4182026}
		a0, b0: GW_Pool
		gw_pool_init(&a0, &r)
		gw_pool_init(&b0, &r)
		p: [2]GW_Program
		gw_program_init(&p[0], &r, false, 0)
		gw_program_init(&p[1], &r, false, 0)
		ok_cnt := 0
		for t in 0..<5000 {
			x := gw_rand_x24(&r)
			c := gw_rng_pick(&r, 2)
			y := gw_program_label(&p[c], x, &a0, &b0, 0 if t < 2500 else 4095)
			g_tw_b = g_tw_a
			pa := gw_tw_step(&g_tw_a, x, c, y)
			pb := gw_tw_step(&g_tw_b, x, c, y ~ 0xF_FFFF)
			assert(pa.word == pb.word && pa.agreed == pb.agreed && pa.missing_hyp == pb.missing_hyp)
			ok_cnt += 1
		}
		sum.v4_leakage_ok = ok_cnt
		fmt.sbprintf(sb, "v4_tinywing_leakage,5000_label_flips,tinywing,5000,%d,5000,10000,10000,PASS_sizeof=%d\n", ok_cnt, size_of(GW_TinyWing))
		sum.v4_rows += 1

		// Gradual-drift 512-tick linear ramp
		g_l256, g_n256, g_all, g_nall, g_shifts: i64
		for seed in 1351..<1383 {
			rg := GW_Rng{x = u32(seed) * 775729}
			pa, pb: GW_Pool
			gw_pool_init(&pa, &rg)
			gw_pool_init(&pb, &rg)
			pp: [2][2]GW_Program
			for i in 0..<2 {
				for j in 0..<2 { gw_program_init(&pp[i][j], &rg, false, 0) }
			}
			mix := gw_rng_next(&rg) & 4095
			for gw_pop32(mix) != 6 { mix = gw_rng_next(&rg) & 4095 }
			gw_tw_reset(&g_tw_a, true, true, true, true)
			for _ in 0..<2048 {
				x := gw_rand_x24(&rg); c := gw_rng_pick(&rg, 2)
				gw_tw_step(&g_tw_a, x, c, gw_program_label(&pp[0][c], x, &pa, &pb, 0))
			}
			sh0 := g_tw_a.shifts
			for t in 0..<512 {
				x := gw_rand_x24(&rg); c := gw_rng_pick(&rg, 2)
				use_new := gw_rng_pick(&rg, 512) < t
				idx := 1 if use_new else 0
				mx := mix if use_new else u32(0)
				gw_tw_step(&g_tw_a, x, c, gw_program_label(&pp[idx][c], x, &pa, &pb, mx))
			}
			for t in 0..<2048 {
				x := gw_rand_x24(&rg); c := gw_rng_pick(&rg, 2)
				y := gw_program_label(&pp[1][c], x, &pa, &pb, mix)
				pr := gw_tw_step(&g_tw_a, x, c, y)
				eb := i64(gw_pop32(pr.word ~ y))
				g_all += eb; g_nall += 20
				if t >= 1792 { g_l256 += eb; g_n256 += 20 }
			}
			g_shifts += i64(g_tw_a.shifts - sh0)
		}
		fmt.sbprintf(sb, "v4_gradual_drift,ramp512_P0A_to_P1AB,tinywing_selfbal,32,l256=%d,post_all=%d,shifts=%d,0,32_fresh_seeds\n",
			gw_pct_err(g_l256, g_n256), gw_pct_err(g_all, g_nall), g_shifts)
		sum.v4_rows += 1
	}

	scens := [5]int{0, 6, 8, 9, 10}
	snames := [5]string{"joint", "unbalanced", "pairedEven", "newSkills", "pure3xor_gates"}
	for si in 0..<5 {
		scen := scens[si]
		modes := 2 if scen == 6 else 1
		for mi in 0..<modes {
			bal_init := false if scen == 10 else (mi == 0)
			nf32, ef32, nn32, en32, wn32, n256, e256, nall, eall, wall: i64
			ag_t, bad_ag, ag_c, bad_c, flips, fbs, calls: i64
			for seed in 1301..<1333 {
				r := GW_Rng{x = u32(seed) * 775729}
				a, b: GW_Pool
				gw_pool_init(&a, &r)
				gw_pool_init(&b, &r)
				p: [2][2]GW_Program
				tk := 4 if scen == 8 else (3 if scen == 10 else 0)
				for i in 0..<2 {
					for j in 0..<2 { gw_program_init(&p[i][j], &r, false, tk) }
				}
				if scen == 6 {
					for j in 0..<2 {
						for g in 0..<GW_L {
							for z in 0..<8 { p[1][j].g[g].tab[z] = u8(gw_rng_pick(&r, 4)) }
						}
					}
				}
				lens := [4]int{2891 + gw_rng_pick(&r, 733), 2917 + gw_rng_pick(&r, 733), 2841 + gw_rng_pick(&r, 733), 2701 + gw_rng_pick(&r, 733)}
				other := GW_Rng{x = u32(seed) * 155093}
				fresh: GW_Pool
				gw_pool_init(&fresh, &other)
				mix := gw_rng_next(&r) & 4095
				for gw_pop32(mix) != 6 { mix = gw_rng_next(&r) & 4095 }
				gw_tw_reset(&g_tw_a, bal_init, true, true, true)
				for ep in 0..<4 {
					which := [4]u32{0, 4095, mix, 4095 ~ mix}
					newp := 1 if (ep == 2 || ep == 3) else 0
					if scen == 9 && ep == 2 { a = fresh; which[2] = 0 }
					last: u32 = 0
					ctx := 0
					prev_c := g_tw_a.calls
					for i in 0..<lens[ep] {
						x := gw_rand_x24(&r)
						c := gw_rng_pick(&r, 2)
						if scen == 8 {
							if (i & 1) != 0 { x = last ~ 0xFF_FFFF; c = ctx }
							else { last = x; ctx = c }
						}
						y := gw_program_label(&p[newp][c], x, &a, &b, which[ep])
						rec := 0
						for u in 0..<GW_N {
							src := b.f[u] if ((which[ep] >> uint(u)) & 1) != 0 else a.f[u]
							if gw_tw_has_in(g_tw_a.bank[:int(g_tw_a.bank_n)], src) { rec += 1 }
						}
						full := (rec == 12)
						pr := gw_tw_step(&g_tw_a, x, c, y)
						if ep == 2 {
							eb := i64(gw_pop32(pr.word ~ y))
							ew := i64(1) if pr.word != y else i64(0)
							nall += 1; eall += eb; wall += ew
							if i < 32 { nf32 += 1; ef32 += eb }
							if i >= 32 && i < 64 { nn32 += 1; en32 += eb; wn32 += ew }
							if i >= lens[ep] - 256 { n256 += 1; e256 += eb }
							ag_t += i64(gw_pop32(pr.agreed))
							bad_ag += i64(gw_pop32(pr.agreed & (pr.word ~ y)))
							if full {
								ag_c += i64(gw_pop32(pr.agreed))
								bad_c += i64(gw_pop32(pr.agreed & (pr.word ~ y)))
							}
						}
					}
					if ep == 2 { calls += i64(g_tw_a.calls - prev_c) }
				}
				flips += i64(g_tw_a.self_unbal_flips)
				fbs += i64(g_tw_a.fb_triggers)
			}
			fmt.sbprintf(sb, "v4_tinywing,%s,%s,32,f32=%d,n32=%d,n32w=%d,l256=%d_all=%d,ag=%d/%d_comp=%d/%d_flips=%d_fb=%d_lin=%d_sz=%d\n",
				snames[si], "tinywing_selfbal" if bal_init else "tinywing_plain",
				gw_pct_err(ef32, nf32 * 20), gw_pct_err(en32, nn32 * 20), gw_pct_err(wn32, nn32),
				gw_pct_err(e256, n256 * 20), gw_pct_err(eall, nall * 20),
				bad_ag, ag_t, bad_c, ag_c, flips, fbs, calls, size_of(GW_TinyWing))
			sum.v4_rows += 1
		}
	}
}

@(private)
gw_v4_suite4_unseg_metawing :: proc(sb: ^strings.Builder, sum: ^GW_Run_Summary) {
	mnames := [6]string{"MetaWingV4_live", "Fixed_M1", "Fixed_LUT", "Fixed_C2", "Fixed_C3", "Fixed_C4"}
	ep_len := [9]int{4096, 4096, 5120, 4096, 2048, 2048, 4096, 5120, 7168}
	mk_3s :: proc "contextless" (r: ^GW_Rng) -> GW_PolySkill {
		p: [GW_D]int
		for i in 0..<GW_D { p[i] = i }
		gw_rng_shuffle_int(r, p[:])
		s1 := [5]int{p[0], p[5], p[6], p[7], p[8]}
		fa :: proc "contextless" (rr: ^GW_Rng, arr: []int) -> GW_Maj {
			m: GW_Maj
			for idx in arr { m.mask |= u32(1) << uint(idx) }
			m.sgn = gw_rng_next(rr) & m.mask
			gw_maj_fix(&m)
			return m
		}
		sk := GW_PolySkill{kind = 1, k = 3}
		sk.f[0] = fa(r, p[0:5]); sk.f[1] = fa(r, s1[:]); sk.f[2] = fa(r, p[9:14])
		return sk
	}
	mk_4s :: proc "contextless" (r: ^GW_Rng) -> GW_PolySkill {
		p: [GW_D]int
		for i in 0..<GW_D { p[i] = i }
		gw_rng_shuffle_int(r, p[:])
		sk := GW_PolySkill{kind = 1, k = 4}
		for m in 0..<4 {
			for i in 0..<3 { sk.f[m].mask |= u32(1) << uint(p[m * 3 + i]) }
			sk.f[m].sgn = gw_rng_next(r) & sk.f[m].mask
			gw_maj_fix(&sk.f[m])
		}
		return sk
	}
	for mode in 0..<6 {
		n_seeds := 32
		tot_ok, tot_n, tail_ok, tail_n, tot_cost, tot_sh, tot_al: i64
		ep_tail_ok, ep_tail_n: [9]i64
		for seed in 1401..<(1401 + n_seeds) {
			r := GW_Rng{x = u32(seed) * 775729}
			f0 := gw_maj_random_k(&r, 5)
			f1a := gw_maj_random_k(&r, 5)
			f1b := gw_maj_random_k(&r, 5)
			for gw_maj_eq(f1a, f1b) { f1b = gw_maj_random_k(&r, 5) }
			s2 := mk_3s(&r)
			pmux: [3]int
			{ p: [GW_D]int; for i in 0..<GW_D { p[i] = i }; gw_rng_shuffle_int(&r, p[:]); pmux = {p[0], p[1], p[2]} }
			smux := [3]int{2 * gw_rng_pick(&r, 2) - 1, 2 * gw_rng_pick(&r, 2) - 1, 2 * gw_rng_pick(&r, 2) - 1}
			pltf: [5]int
			{ p: [GW_D]int; for i in 0..<GW_D { p[i] = i }; gw_rng_shuffle_int(&r, p[:]); for i in 0..<5 { pltf[i] = p[i] } }
			sltf: [5]int
			for i in 0..<5 { sltf[i] = 2 * gw_rng_pick(&r, 2) - 1 }
			s7 := mk_3s(&r)
			s8 := mk_4s(&r)

			gw_mw_reset(&g_mw)
			for ep in 0..<9 {
				last: u32 = 0
				for t in 0..<ep_len[ep] {
					x := gw_rand_x24(&r)
					if (ep == 1 || ep == 5) && (t & 1) != 0 { x = last ~ 0xFF_FFFF }
					last = x
					y := 1
					switch ep {
					case 0, 4: y = gw_maj_eval_pm1(f0, x)
					case 1, 5: y = gw_maj_eval_pm1(f1a, x) * gw_maj_eval_pm1(f1b, x)
					case 2:    y = gw_ps_eval_pm1(&s2, x)
					case 3:
						b0 := (1 if ((x >> uint(pmux[0])) & 1) != 0 else -1) * smux[0]
						b1 := (1 if ((x >> uint(pmux[1])) & 1) != 0 else -1) * smux[1]
						b2 := (1 if ((x >> uint(pmux[2])) & 1) != 0 else -1) * smux[2]
						y = b1 if b0 > 0 else b2
					case 6:
						b0 := (1 if ((x >> uint(pltf[0])) & 1) != 0 else -1) * sltf[0]
						b1 := (1 if ((x >> uint(pltf[1])) & 1) != 0 else -1) * sltf[1]
						b2 := (1 if ((x >> uint(pltf[2])) & 1) != 0 else -1) * sltf[2]
						b3 := (1 if ((x >> uint(pltf[3])) & 1) != 0 else -1) * sltf[3]
						b4 := (1 if ((x >> uint(pltf[4])) & 1) != 0 else -1) * sltf[4]
						y = 1 if (3*b0 + 2*b1 + b2 - b3 - b4 >= 0) else -1
					case 7: y = gw_ps_eval_pm1(&s7, x)
					case:   y = gw_ps_eval_pm1(&s8, x)
					}
					pr := gw_mw_step(&g_mw, x, y, mode)
					tot_n += 1
					if pr == y { tot_ok += 1 }
					if t >= ep_len[ep] - 512 {
						tail_n += 1; if pr == y { tail_ok += 1 }
						ep_tail_n[ep] += 1; if pr == y { ep_tail_ok[ep] += 1 }
					}
				}
			}
			tot_cost += g_mw.compute_cost
			tot_sh += i64(g_mw.shelter_hits)
			tot_al += i64(g_mw.alarms)
		}
		if mode == 0 {
			sum.v4_metawing_tail512 = gw_pct_ok(tail_ok, tail_n)
			sum.v4_metawing_cost = tot_cost / i64(n_seeds)
			sum.v4_metawing_sh_hits = tot_sh
			sum.v4_metawing_alarms = tot_al
		}
		fmt.sbprintf(sb, "v4_unseg_metawing,9_regimes_37888ticks,%s,%d,all=%d,tail512=%d,cost=%d,sh_hits=%d,alarms=%d,ep=%d/%d/%d/%d/%d/%d/%d/%d/%d\n",
			mnames[mode], n_seeds, gw_pct_ok(tot_ok, tot_n), gw_pct_ok(tail_ok, tail_n),
			tot_cost / i64(n_seeds), tot_sh, tot_al,
			gw_pct_ok(ep_tail_ok[0], ep_tail_n[0]), gw_pct_ok(ep_tail_ok[1], ep_tail_n[1]), gw_pct_ok(ep_tail_ok[2], ep_tail_n[2]),
			gw_pct_ok(ep_tail_ok[3], ep_tail_n[3]), gw_pct_ok(ep_tail_ok[4], ep_tail_n[4]), gw_pct_ok(ep_tail_ok[5], ep_tail_n[5]),
			gw_pct_ok(ep_tail_ok[6], ep_tail_n[6]), gw_pct_ok(ep_tail_ok[7], ep_tail_n[7]), gw_pct_ok(ep_tail_ok[8], ep_tail_n[8]))
		sum.v4_rows += 1
	}
}

@(private)
gw_v4_suite5_3layer_recursive :: proc(sb: ^strings.Builder, sum: ^GW_Run_Summary) {
	rec_l2_ok, rec_l3_ok, rec_l3_word, lin_l3_ok, tot: i64
	k_all := [2]int{3, 5}
	p2_idx :: #force_inline proc "contextless" (a_in, b_in: int) -> int {
		a, b := a_in, b_in
		if a > b { a, b = b, a }
		return (a * (39 - a)) / 2 + b - a - 1
	}
	for seed in 1501..<1533 {
		r := GW_Rng{x = u32(seed) * 2654435761}
		t1: [12]GW_Maj
		for i in 0..<12 { t1[i] = gw_maj_random_k(&r, 3 if (i & 1) != 0 else 5) }
		p2: GW_Program
		gw_program_init(&p2, &r, false, 0)
		g3: [4]GW_Gate
		perm20: [20]int
		for i in 0..<20 { perm20[i] = i }
		for j in 0..<4 {
			gw_rng_shuffle_int(&r, perm20[:])
			g3[j].a = u8(perm20[0]); g3[j].b = u8(perm20[1]); g3[j].c = u8(perm20[2])
			for z in 0..<8 { g3[j].tab[z] = u8(z & 3) }
			gw_rng_shuffle_u8(&r, g3[j].tab[:])
		}
		eval_teacher :: proc "contextless" (x: u32, t1: ^[12]GW_Maj, p2: ^GW_Program, g3: ^[4]GW_Gate) -> (y2, y3: u32) {
			h: u32 = 0
			for i in 0..<12 { h |= u32(gw_maj_eval_bit(t1[i], x)) << uint(i) }
			for j in 0..<GW_L { y2 |= u32(gw_gate_eval(&p2.g[j], h)) << uint(2 * j) }
			for j in 0..<4 { y3 |= u32(gw_gate_eval(&g3[j], y2)) << uint(2 * j) }
			return
		}
		g_l1_s1 = {}
		g_l1_c2 = {}
		lin3: [8][GW_D]i16
		for _ in 0..<2048 {
			x := gw_rand_x24(&r)
			y2, y3 := eval_teacher(x, &t1, &p2, &g3)
			for b in 0..<8 {
				z := 0
				for i in 0..<GW_D {
					xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
					z += int(lin3[b][i]) * xi
				}
				tg := 1 if ((y3 >> uint(b)) & 1) != 0 else -1
				if z * tg < 8 {
					for i in 0..<GW_D {
						xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
						lin3[b][i] = i16(int(lin3[b][i]) + tg * xi)
					}
				}
			}
			for j in 0..<GW_L {
				a := 1 if ((y2 >> uint(2 * j)) & 1) != 0 else -1
				b := 1 if ((y2 >> uint(2 * j + 1)) & 1) != 0 else -1
				ab := a * b
				gw_bt12_add(&g_l1_c2[j][0], x, a)
				gw_bt12_add(&g_l1_c2[j][1], x, b)
				gw_bt12_add(&g_l1_c2[j][2], x, ab)
				for i in 0..<GW_D {
					xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
					g_l1_s1[j][0][i] = i16(int(g_l1_s1[j][0][i]) + xi * a)
					g_l1_s1[j][1][i] = i16(int(g_l1_s1[j][1][i]) + xi * b)
					g_l1_s1[j][2][i] = i16(int(g_l1_s1[j][2][i]) + xi * ab)
				}
			}
		}
		props: [96]GW_Prop
		np := 0
		push_p :: proc "contextless" (props: ^[96]GW_Prop, np: ^int, mm: GW_Maj, sc: int) {
			idx := 0
			for idx < np^ && !gw_maj_eq(props[idx].m, mm) { idx += 1 }
			if idx == np^ && np^ == 96 {
				if sc <= props[95].score { return }
				idx -= 1
			} else if idx == np^ {
				np^ += 1
			} else if props[idx].score >= sc {
				return
			}
			props[idx] = GW_Prop{m = mm, score = sc}
			for idx > 0 && props[idx].score > props[idx - 1].score {
				props[idx], props[idx - 1] = props[idx - 1], props[idx]
				idx -= 1
			}
		}
		for j in 0..<GW_L {
			for a in -1..=1 {
				for b in -1..=1 {
					for g in -1..=1 {
						if 9*a + 3*b + g <= 0 { continue }
						wv: [GW_D]i64
						for i in 0..<GW_D {
							wv[i] = i64(a*int(g_l1_s1[j][0][i]) + b*int(g_l1_s1[j][1][i]) + g*int(g_l1_s1[j][2][i]))
						}
						kh, sc := gw_infer_width_mf(&wv, k_all[:], 0)
						vv: [GW_D]i8
						push_p(&props, &np, gw_top_k_maj(&wv, kh, &vv), sc)
					}
				}
			}
			for ch in 0..<3 {
				pr := gw_discover_2xor(&g_l1_c2[j][ch], k_all[:], 0, 2, 8)
				if pr.valid { push_p(&props, &np, pr.a, pr.score); push_p(&props, &np, pr.b, pr.score) }
			}
		}
		l1: [24]GW_Maj
		nl1 := np if np < 24 else 24
		for i in 0..<nl1 { l1[i] = props[i].m }

		gw_sv_reset(&g_sv, true, 32)
		tc2 := 0
		for a in 0..<nl1 {
			for b in (a + 1)..<nl1 {
				for c in (b + 1)..<nl1 {
					g_ts[tc2] = GW_Triple{i = u8(a), j = u8(b), k = u8(c)}
					tc2 += 1
				}
			}
		}
		g_fb = {}
		for _ in 0..<384 {
			x := gw_rand_x24(&r)
			y2, _ := eval_teacher(x, &t1, &p2, &g3)
			u: u32 = 0
			for i in 0..<nl1 { u |= u32(gw_maj_eval_bit(l1[i], x)) << uint(i) }
			gw_sv_step(&g_sv, u, nl1, y2, true, true, &g_fb, g_ts[:tc2])
		}
		g_l3_s1 = {}
		g_l3_m2 = {}
		for _ in 0..<64 {
			x := gw_rand_x24(&r)
			y2, y3 := eval_teacher(x, &t1, &p2, &g3)
			u: u32 = 0
			for i in 0..<nl1 { u |= u32(gw_maj_eval_bit(l1[i], x)) << uint(i) }
			h2 := gw_sv_step(&g_sv, u, nl1, y2, true, false, &g_fb, g_ts[:tc2]).word
			for j in 0..<4 {
				a := 1 if ((y3 >> uint(2 * j)) & 1) != 0 else -1
				b := 1 if ((y3 >> uint(2 * j + 1)) & 1) != 0 else -1
				ab := a * b
				for i in 0..<20 {
					zi := 1 if ((h2 >> uint(i)) & 1) != 0 else -1
					g_l3_s1[j][0][i] = i16(int(g_l3_s1[j][0][i]) + zi * a)
					g_l3_s1[j][1][i] = i16(int(g_l3_s1[j][1][i]) + zi * b)
					g_l3_s1[j][2][i] = i16(int(g_l3_s1[j][2][i]) + zi * ab)
				}
				pp := 0
				for i in 0..<20 {
					zi := 1 if ((h2 >> uint(i)) & 1) != 0 else -1
					for k in (i + 1)..<20 {
						zk := 1 if ((h2 >> uint(k)) & 1) != 0 else -1
						g_l3_m2[j][0][pp] = i16(int(g_l3_m2[j][0][pp]) + zi * zk * a)
						g_l3_m2[j][1][pp] = i16(int(g_l3_m2[j][1][pp]) + zi * zk * b)
						g_l3_m2[j][2][pp] = i16(int(g_l3_m2[j][2][pp]) + zi * zk * ab)
						pp += 1
					}
				}
			}
		}
		g_l3_pool = {}
		for j in 0..<4 {
			sc: [20]int
			id: [20]int
			for i in 0..<20 {
				id[i] = i
				best := 0
				for ch in 0..<3 {
					mx2 := 0
					for k in 0..<20 {
						if k == i { continue }
						v := int(gw_iabs32(i32(g_l3_m2[j][ch][p2_idx(i, k)])))
						if v > mx2 { mx2 = v }
					}
					vv := int(gw_iabs32(i32(g_l3_s1[j][ch][i]))) + mx2
					if vv > best { best = vv }
				}
				sc[i] = best
			}
			for i in 1..<20 {
				ki := id[i]
				kv := sc[ki]
				p := i - 1
				for p >= 0 && (sc[id[p]] < kv || (sc[id[p]] == kv && id[p] > ki)) {
					id[p + 1] = id[p]
					p -= 1
				}
				id[p + 1] = ki
			}
			t8: [8]u8
			for i in 0..<8 { t8[i] = u8(id[i]) }
			for i in 1..<8 {
				kv := t8[i]
				p := i - 1
				for p >= 0 && t8[p] > kv { t8[p + 1] = t8[p]; p -= 1 }
				t8[p + 1] = kv
			}
			c := 0
			for i in 0..<8 {
				for k in (i + 1)..<8 {
					for m in (k + 1)..<8 {
						g_l3_pool[j][c] = GW_MiniHist{rows = 0, a = t8[i], b = t8[k], c = t8[m], loss = 0}
						c += 1
					}
				}
			}
		}
		for _ in 0..<128 {
			x := gw_rand_x24(&r)
			y2, y3 := eval_teacher(x, &t1, &p2, &g3)
			u: u32 = 0
			for i in 0..<nl1 { u |= u32(gw_maj_eval_bit(l1[i], x)) << uint(i) }
			h2 := gw_sv_step(&g_sv, u, nl1, y2, true, false, &g_fb, g_ts[:tc2]).word
			for j in 0..<4 {
				yj := int((y3 >> uint(2 * j)) & 3)
				for k in 0..<GW_SHORT_T {
					rk := gw_mh_key(&g_l3_pool[j][k], h2)
					sv := gw_mh_get_sym(&g_l3_pool[j][k], rk)
					if sv < 0 { gw_mh_set_sym(&g_l3_pool[j][k], rk, yj) }
					else if sv != yj && g_l3_pool[j][k].loss < 255 { g_l3_pool[j][k].loss += 1 }
				}
			}
		}
		w3: [4]GW_Winner
		for j in 0..<4 {
			bk := 0
			for k in 1..<GW_SHORT_T { if g_l3_pool[j][k].loss < g_l3_pool[j][bk].loss { bk = k } }
			bm := &g_l3_pool[j][bk]
			w3[j].q = GW_Triple{i = bm.a, j = bm.b, k = bm.c}
			for rr in 0..<8 {
				sv := gw_mh_get_sym(bm, rr)
				w3[j].y[rr] = u8(sv) if sv >= 0 else 0
			}
		}
		for _ in 0..<512 {
			x := gw_rand_x24(&r)
			y2, y3 := eval_teacher(x, &t1, &p2, &g3)
			u: u32 = 0
			for i in 0..<nl1 { u |= u32(gw_maj_eval_bit(l1[i], x)) << uint(i) }
			p_l2: u32 = 0
			for j in 0..<GW_L {
				z := g_sv.model[j].y[gw_triple_key(&g_sv.model[j].q, u)]
				p_l2 |= u32(z if z < 4 else 0) << uint(2 * j)
			}
			p_l3: u32 = 0
			for j in 0..<4 {
				p_l3 |= u32(w3[j].y[gw_triple_key(&w3[j].q, p_l2)]) << uint(2 * j)
			}
			plin: u32 = 0
			for b in 0..<8 {
				z := 0
				for i in 0..<GW_D {
					xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
					z += int(lin3[b][i]) * xi
				}
				if z >= 0 { plin |= u32(1) << uint(b) }
			}
			rec_l2_ok += i64(20 - gw_pop32(p_l2 ~ y2))
			rec_l3_ok += i64(8 - gw_pop32(p_l3 ~ y3))
			if p_l3 == y3 { rec_l3_word += 1 }
			lin_l3_ok += i64(8 - gw_pop32(plin ~ y3))
			tot += 1
		}
	}
	sum.v4_3layer_l2_bps = gw_pct_ok(rec_l2_ok, tot * 20)
	sum.v4_3layer_l3_bps = gw_pct_ok(rec_l3_ok, tot * 8)
	sum.v4_3layer_word_bps = gw_pct_ok(rec_l3_word, tot)
	sum.v4_3layer_lin_bps = gw_pct_ok(lin_l3_ok, tot * 8)
	fmt.sbprintf(sb, "v4_3layer_recursive,x24_L1_L2_L3,zero_oracle_3layer,32,l2_bit=%d,l3_bit=%d,l3_word=%d,lin_l3_bit=%d,tot=%d\n",
		sum.v4_3layer_l2_bps, sum.v4_3layer_l3_bps, sum.v4_3layer_word_bps, sum.v4_3layer_lin_bps, tot)
	sum.v4_rows += 1
}

gw_run_all_suites :: proc(v3_sb, v4_sb: ^strings.Builder, mother: ^GW_Mother_Constitutional_State) -> GW_Run_Summary {
	sum: GW_Run_Summary
	p, t, q, ok := gw_verify_indices()
	assert(ok)
	sum.index_pair_count = p
	sum.index_triple_count = t
	sum.index_quad_count = q
	sum.mother_sha256_hex = gw_hex32(gw_mother_sha256(mother))

	gw_v3_suite1_3xor(v3_sb, &sum)
	gw_v3_suite2_width_and_gauge(v3_sb, &sum)
	gw_v3_suite3_memory_and_shortlist(v3_sb, &sum)
	gw_v3_suite4_smith_meta(v3_sb, &sum)
	gw_v3_suite5_myne_and_v2_shelter(v3_sb, &sum)

	gw_v4_suite1_4xor(v4_sb, &sum)
	gw_v4_suite2_nonmaj_lut(v4_sb, &sum)
	gw_v4_suite3_tinywing(v4_sb, &sum)
	gw_v4_suite4_unseg_metawing(v4_sb, &sum)
	gw_v4_suite5_3layer_recursive(v4_sb, &sum)

	// Populate & self-verify remaining Ocellus Contract receipts (causal, witness, contested, dormant shelter, S_256 invariance).
	cs_bad := Causal_Stamp{source_epoch = 10, available_epoch = 9, origin_root = 1}
	r_c, ok_c := gw_ocellus_emit_discovery(1, 0, 100, cs_bad, 0x1234, 1, 1, true)
	sum.ocellus.causal_refused = !ok_c && r_c.identity == .Refused_Fail_Closed
	gw_push_ocellus(&sum.ocellus, r_c)

	cs_ok := Causal_Stamp{source_epoch = 10, available_epoch = 10, origin_root = 0x55AA}
	r_mw, ok_mw := ocellus_make_receipt(
		.Glasswing_Moment, 2, 0, 0, 100, cs_ok, 0,
		.True, .Confirmed_Distinct, .Iron_Exact,
		Probe_Action{probe_cost = 1, consult_region_r = 1},
	)
	sum.ocellus.missing_witness_refused = !ok_mw && r_mw.identity == .Refused_Fail_Closed
	gw_push_ocellus(&sum.ocellus, r_mw)

	r_sh, ok_sh := gw_ocellus_emit_shortlist(3, 0, 1, false, true, true, cs_ok, 56)
	sum.ocellus.missing_hyp_contested = !ok_sh && r_sh.belnap == .Contested && r_sh.identity == .Refused_Fail_Closed
	gw_push_ocellus(&sum.ocellus, r_sh)

	r_dorm, ok_dorm := gw_ocellus_emit_shelter(4, false, true, cs_ok, 12)
	sum.ocellus.dormant_shelter_neither = ok_dorm && r_dorm.belnap == .Neither && (r_dorm.flags & OCELLUS_FLAG_TOMBSTONED) == 0 && (r_dorm.flags & OCELLUS_FLAG_IS_PROVISIONAL) != 0
	gw_push_ocellus(&sum.ocellus, r_dorm)

	r_meta, ok_meta := gw_ocellus_emit_meta(5, 1800, 32, cs_ok, true, true)
	if ok_meta { gw_push_ocellus(&sum.ocellus, r_meta) }

	// NB2-G1 S_256 gauge-tie permutation invariance check (256 distinct handle permutations).
	s256_ok := true
	for perm in u64(0)..<256 {
		ha := (perm * 0x9E37_79B9_7F4A_7C15) | 1
		hb := ((perm + 17) * 0xBF58_476D_1CE4_E5B9) | 2
		r1, ok1 := gw_ocellus_compare_gauge_pair(ha, 10000, 10000, hb, 10000, 10000, cs_ok, 0, 8)
		r2, ok2 := gw_ocellus_compare_gauge_pair(hb, 10000, 10000, ha, 10000, 10000, cs_ok, 0, 8)
		if !ok1 || !ok2 || !ocellus_epistemic_equal(r1, r2) || r1.identity != .Confirmed_Tie {
			s256_ok = false
			break
		}
	}
	sum.ocellus.s256_perm_invariant = s256_ok

	return sum
}
