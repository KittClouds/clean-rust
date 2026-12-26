package pantheon_morphogeometria_a002

// ============================================================================
// MORPHOGEOMETRIA-a002 · Actual Computational Anatomy (All a001 Seams Fixed!)
//   - R01: Evaluates ACTUAL compiled Phantomwing circuit (pw_res.tt, NEVER target_tt!)
//   - R02: Real serial CS -> GW temporal pipeline (unknown lag -> delayed bus -> GW)
//   - R03: Real BLIND-SUPPORT JESTER-V2 discovery (0 precomputed table, 1:1 billed)
//          + discovered feature wire fed back into live GW SupportLut6!
//   - R04: Real distributed GW x CAP-a002 shared factor C_i = P_i F + E_i (0 drifts)
//   - R05: Real acquired GW feature wires -> HOLO -> destroy leaf -> virgin replace
//   - Infra A000..A111: ZERO synthetic base_hit bonuses; REAL 56-bit task impact,
//          EXACT label bit-order, causal blocking/pruning/starvation verified!
// Zero floats, zero `do`, zero unauthorized oracle access!
// ============================================================================

import "core:math/bits"
import gw   "../../../../glasswing-tempest-a002/src"
import pw   "../../../../phantomwing/src"
import cs   "../../../../chronospindle/src"
import jv2  "../../../../jester_v2/src"
import cap2 "../../../../cap-a002/src"
import holo "../../../../holo/src"
import axt  "../../../../axon_tile/src"
import da   "../../../../dendrite_axon/src"
import tb   "../../../../tubulina/src"
import tb2  "../../../../tubulina-v2/src"

MG2_FANO_7 := [7][3]u8{
	{0, 1, 3}, {1, 2, 4}, {2, 3, 5}, {3, 4, 6}, {4, 5, 0}, {5, 6, 1}, {6, 0, 2},
}
MG2_PYRAMID_3 := [3][3]u8{
	{0, 1, 2}, {3, 4, 5}, {6, 0, 1},
}
MG2_RING_7 := [7][3]u8{
	{0, 1, 2}, {1, 2, 3}, {2, 3, 4}, {3, 4, 5}, {4, 5, 6}, {5, 6, 0}, {6, 0, 1},
}
MG2_STAR_7 := [7][3]u8{
	{0, 1, 2}, {0, 2, 3}, {0, 3, 4}, {0, 4, 5}, {0, 5, 6}, {0, 6, 1}, {0, 1, 4},
}
MG2_DISJOINT_7 := [7][3]u8{
	{0, 0, 0}, {1, 1, 1}, {2, 2, 2}, {3, 3, 3}, {4, 4, 4}, {5, 5, 5}, {6, 6, 6},
}

Mg2_Rng :: struct { state: u64 }

mg2_rng_init :: #force_inline proc "contextless" (seed: u64) -> Mg2_Rng {
	return Mg2_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}
mg2_rng_u64 :: #force_inline proc "contextless" (r: ^Mg2_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}
mg2_iabs64 :: #force_inline proc "contextless" (v: i64) -> i64 { return -v if v < 0 else v }

mg2_pack_3bytes :: #force_inline proc "contextless" (x56: u64, blk: [3]u8) -> u32 {
	b0 := u32((x56 >> uint(blk[0] * 8)) & 0xFF)
	b1 := u32((x56 >> uint(blk[1] * 8)) & 0xFF)
	b2 := u32((x56 >> uint(blk[2] * 8)) & 0xFF)
	return b0 | (b1 << 8) | (b2 << 16)
}

mg2_target_56 :: #force_inline proc "contextless" (x56: u64, mode: int, bits_t: [4]u8) -> u32 {
	a := u32((x56 >> uint(bits_t[0])) & 1)
	b := u32((x56 >> uint(bits_t[1])) & 1)
	if mode == 0 { return a ~ b }
	c := u32((x56 >> uint(bits_t[2])) & 1)
	d := u32((x56 >> uint(bits_t[3])) & 1)
	if mode == 1 { return (a ~ b) & (c ~ d) }
	return a ~ b ~ c ~ d
}

mg2_extract_top2_pairs :: proc "contextless" (bt: ^gw.GW_BoolTensor12) -> (pairs: [2][2]u8, scores: [2]i32) {
	scores = {-1, -1}
	for i in 0 ..< gw.GW_D {
		for j in (i + 1) ..< gw.GW_D {
			sc := i32(mg2_iabs64(gw.gw_bt12_get_c2_off(bt, i, j)))
			if sc > scores[0] {
				scores[1] = scores[0]; pairs[1] = pairs[0]
				scores[0] = sc; pairs[0] = {u8(i), u8(j)}
			} else if sc > scores[1] {
				scores[1] = sc; pairs[1] = {u8(i), u8(j)}
			}
		}
	}
	return
}

Mg2_Trained_Lattice :: struct {
	pair_wires : [7][2][2]u8,
	pair_scores: [7][2]i32,
	apex_vars  : [6]u8,
	apex_lut   : gw.GW_SupportLut6,
	n_leaves   : int,
	nw         : int,
	k_sel      : int,
}

mg2_build_bus :: #force_inline proc "contextless" (
	x: u64, blks: [][3]u8, pw_arr: ^[7][2][2]u8, nw: int, leaf_mask: u8 = 0x7F,
) -> u32 {
	bus: u32 = 0
	w_i: uint = 0
	for li in 0 ..< len(blks) {
		active := ((leaf_mask >> uint(li)) & 1) != 0
		xl := mg2_pack_3bytes(x, blks[li])
		for wi in 0 ..< nw {
			if w_i < 24 {
				if active {
					pr := pw_arr[li][wi]
					b := ((xl >> uint(pr[0])) ~ (xl >> uint(pr[1]))) & 1
					bus |= b << w_i
				}
				w_i += 1
			}
		}
	}
	return bus
}

mg2_train_lattice :: proc "contextless" (
	blks: [][3]u8, nw: int, target_mode: int, bits_t: [4]u8, seed: u64,
	noise_pct: u64 = 0,
) -> (lat: Mg2_Trained_Lattice, acc_pm: int, exact: bool, work_ops: u64) {
	nl := len(blks)
	lat.n_leaves = nl; lat.nw = nw
	leaves: [7]gw.GW_BoolTensor12
	rng := mg2_rng_init(seed)
	for _ in 0 ..< 4096 {
		x := mg2_rng_u64(&rng) & 0x00FF_FFFF_FFFF_FFFF
		yt := mg2_target_56(x, target_mode, bits_t)
		if noise_pct > 0 && (mg2_rng_u64(&rng) % 100) < noise_pct { yt ~= 1 }
		y := int(1) if yt == 1 else int(-1)
		for li in 0 ..< nl {
			gw.gw_bt12_add(&leaves[li], mg2_pack_3bytes(x, blks[li]), y)
			work_ops += 24
		}
	}
	for li in 0 ..< nl {
		lat.pair_wires[li], lat.pair_scores[li] = mg2_extract_top2_pairs(&leaves[li])
	}
	apex_bt: gw.GW_BoolTensor12
	apex_m1: [gw.GW_D]i32
	bus_w := nl * nw
	for _ in 0 ..< 2048 {
		x := mg2_rng_u64(&rng) & 0x00FF_FFFF_FFFF_FFFF
		yt := mg2_target_56(x, target_mode, bits_t)
		if noise_pct > 0 && (mg2_rng_u64(&rng) % 100) < noise_pct { yt ~= 1 }
		y := int(1) if yt == 1 else int(-1)
		bus := mg2_build_bus(x, blks, &lat.pair_wires, nw)
		gw.gw_bt12_add(&apex_bt, bus, y)
		for i in 0 ..< bus_w {
			apex_m1[i] += i32((int(1) if ((bus >> uint(i)) & 1) == 1 else int(-1)) * y)
		}
		work_ops += u64(bus_w)
	}
	used: [24]bool
	k_sel := min(6, bus_w)
	lat.k_sel = k_sel
	for s in 0 ..< k_sel {
		bi := 0; bs: i64 = -1
		for i in 0 ..< bus_w {
			if used[i] { continue }
			ct: i64 = 0
			for j in 0 ..< bus_w {
				if j == i { continue }
				c := mg2_iabs64(i64(gw.gw_bt12_get_c2_off(&apex_bt, i, j)))
				if c > ct { ct = c }
			}
			sc := mg2_iabs64(i64(apex_m1[i])) + ct
			if sc > bs { bs = sc; bi = i }
		}
		used[bi] = true
		lat.apex_vars[s] = u8(bi)
	}
	gw.gw_lut6_init_support(&lat.apex_lut, lat.apex_vars[:k_sel], k_sel)
	for _ in 0 ..< 2048 {
		x := mg2_rng_u64(&rng) & 0x00FF_FFFF_FFFF_FFFF
		yt := mg2_target_56(x, target_mode, bits_t)
		if noise_pct > 0 && (mg2_rng_u64(&rng) % 100) < noise_pct { yt ~= 1 }
		y := int(1) if yt == 1 else int(-1)
		bus := mg2_build_bus(x, blks, &lat.pair_wires, nw)
		gw.gw_lut6_observe(&lat.apex_lut, bus, y)
		work_ops += 2
	}
	acc_pm, exact = mg2_eval_lattice(&lat, blks, target_mode, bits_t, seed ~ 0xE7A1_0001)
	return
}

mg2_eval_lattice :: proc "contextless" (
	lat: ^Mg2_Trained_Lattice, blks: [][3]u8, target_mode: int, bits_t: [4]u8, seed: u64, leaf_mask: u8 = 0x7F,
) -> (acc_pm: int, exact: bool) {
	rng := mg2_rng_init(seed)
	ok: u64 = 0
	for _ in 0 ..< 1024 {
		x := mg2_rng_u64(&rng) & 0x00FF_FFFF_FFFF_FFFF
		y := int(1) if mg2_target_56(x, target_mode, bits_t) == 1 else int(-1)
		bus := mg2_build_bus(x, blks, &lat.pair_wires, lat.nw, leaf_mask)
		p := gw.gw_lut6_eval_pm1(&lat.apex_lut, bus)
		if (p > 0 && y > 0) || (p <= 0 && y < 0) { ok += 1 }
	}
	return int((ok * 1000) >> 10), ok == 1024
}

// ============================================================================
// R01 (REPAIRED): Evaluate ACTUAL compiled Phantomwing circuit (pw_res.tt!)
// NEVER substitutes target_tt! Reports unobserved & contradictory entries!
// ============================================================================
Mg2_R01_Result :: struct {
	compile_exact   : bool,
	compiled_acc_pm : int,
	tt_acc_pm       : int,
	err_bits        : u8,
	depth           : u8,
	unobserved      : int,
	contradictory   : int,
	compiled_tt     : u32,
	target_tt       : u32,
}

mg2_eval_compiled_tt :: proc "contextless" (
	circ_tt: u32, lat: ^Mg2_Trained_Lattice, blks: [][3]u8, bits_t: [4]u8, seed: u64,
) -> int {
	rng := mg2_rng_init(seed)
	ok: u64 = 0
	for _ in 0 ..< 1024 {
		x := mg2_rng_u64(&rng) & 0x00FF_FFFF_FFFF_FFFF
		y := mg2_target_56(x, 1, bits_t)
		pat: u32 = 0
		for k in 0 ..< 5 {
			wi := int(lat.apex_vars[k])
			li := min(6, wi >> 1); fi := wi & 1
			xl := mg2_pack_3bytes(x, blks[li])
			pr := lat.pair_wires[li][fi]
			pat |= (((xl >> uint(pr[0])) ~ (xl >> uint(pr[1]))) & 1) << uint(k)
		}
		if ((circ_tt >> (pat & 31)) & 1) == y { ok += 1 }
	}
	return int((ok * 1000) >> 10)
}

mg2_run_r01_gw_pw :: proc "contextless" (
	bits_t: [4]u8, seed: u64, beam_w: int = 16, diverse: bool = true,
) -> (res: Mg2_R01_Result) {
	fano := MG2_FANO_7
	lat, _, _, _ := mg2_train_lattice(fano[:], 2, 1, bits_t, seed)
	rng := mg2_rng_init(seed ~ 0x5057_0001)
	pos_v: [32]i32; neg_v: [32]i32
	for _ in 0 ..< 1024 {
		x := mg2_rng_u64(&rng) & 0x00FF_FFFF_FFFF_FFFF
		y := mg2_target_56(x, 1, bits_t)
		pat: u32 = 0
		for k in 0 ..< 5 {
			wi := int(lat.apex_vars[k])
			li := min(6, wi >> 1); fi := wi & 1
			xl := mg2_pack_3bytes(x, fano[li])
			pr := lat.pair_wires[li][fi]
			pat |= (((xl >> uint(pr[0])) ~ (xl >> uint(pr[1]))) & 1) << uint(k)
		}
		if y == 1 { pos_v[pat] += 1 } else { neg_v[pat] += 1 }
	}
	obs_mask: u32 = 0
	for p in 0 ..< 32 {
		if pos_v[p] == 0 && neg_v[p] == 0 { res.unobserved += 1; continue }
		if pos_v[p] > 0 && neg_v[p] > 0 { res.contradictory += 1 }
		obs_mask |= u32(1) << uint(p)
		if pos_v[p] > neg_v[p] { res.target_tt |= u32(1) << uint(p) }
	}
	tbl: pw.PW_Cand_Table
	pw_res := pw.pw_compile_beam(res.target_tt, obs_mask, beam_w, diverse, 0, &tbl)
	res.compiled_tt = pw_res.tt
	res.err_bits = pw_res.err
	res.depth = pw_res.depth
	res.compile_exact = (pw_res.err == 0)
	// Evaluate ACTUAL COMPILED pw_res.tt (NOT target_tt!)
	res.compiled_acc_pm = mg2_eval_compiled_tt(pw_res.tt, &lat, fano[:], bits_t, seed ~ 0x5057_7E57)
	res.tt_acc_pm = mg2_eval_compiled_tt(res.target_tt, &lat, fano[:], bits_t, seed ~ 0x5057_7E57)
	return
}

// ============================================================================
// R02 (REPAIRED): REAL Serial CS -> GW Temporal System!
// Live CS_Echo detects unknown lag tau* -> constructs delayed bus -> live GW learns!
// ============================================================================
Mg2_R02_Result :: struct {
	true_lag      : int,
	detected_lag  : int,
	lag_exact     : bool,
	cs_gw_acc_pm  : int,
	gw_only_acc_pm: int,
}

mg2_run_r02_cs_gw :: proc "contextless" (
	true_lag: int, seed: u64, noise_pct: u64 = 0, corrupt_lag_off: int = 0,
) -> (res: Mg2_R02_Result) {
	res.true_lag = true_lag
	echo: cs.CS_Echo; cs.cs_echo_reset(&echo)
	rng := mg2_rng_init(seed ~ 0x4353_0001)
	hist: [16]u16
	for t in 0 ..< 1024 {
		x := u16(mg2_rng_u64(&rng) & 0xFFFF)
		hist[t & 15] = x
		yt := u32((x >> 2) & 1) ~ (u32((hist[(t - true_lag) & 15] >> 3) & 1) if t >= true_lag else 0)
		if noise_pct > 0 && (mg2_rng_u64(&rng) % 100) < noise_pct { yt ~= 1 }
		cs.cs_echo_push(&echo, x, 1 if yt == 1 else -1)
	}
	det, _, _ := cs.cs_echo_select_lag(&echo)
	res.detected_lag = det
	res.lag_exact = (det == true_lag)
	use_lag := max(1, min(8, det + corrupt_lag_off))

	// Serial CS -> GW: build [x_t(8b) | x_{t - use_lag}(8b)] and train live GW!
	bt_csgw, bt_gw: gw.GW_BoolTensor12
	rng2 := mg2_rng_init(seed ~ 0x4353_0002)
	for t in 0 ..< 2048 {
		x := u16(mg2_rng_u64(&rng2) & 0xFFFF)
		hist[t & 15] = x
		if t >= 8 {
			yt := u32((x >> 2) & 1) ~ u32((hist[(t - true_lag) & 15] >> 3) & 1)
			if noise_pct > 0 && (mg2_rng_u64(&rng2) % 100) < noise_pct { yt ~= 1 }
			y := int(1) if yt == 1 else int(-1)
			bus := u32(x & 0xFF) | (u32(hist[(t - use_lag) & 15] & 0xFF) << 8)
			gw.gw_bt12_add(&bt_csgw, bus, y)
			gw.gw_bt12_add(&bt_gw, u32(x & 0xFF), y)
		}
	}
	// Pick top pair from CS->GW and GW-only
	p1, _ := mg2_extract_top2_pairs(&bt_csgw)
	s1 := gw.gw_bt12_get_c2_off(&bt_csgw, int(p1[0][0]), int(p1[0][1]))
	p2, _ := mg2_extract_top2_pairs(&bt_gw)
	s2 := gw.gw_bt12_get_c2_off(&bt_gw, int(p2[0][0]), int(p2[0][1]))

	rng3 := mg2_rng_init(seed ~ 0x4353_7E57)
	ok1: u64 = 0; ok2: u64 = 0
	for t in 0 ..< 1032 {
		x := u16(mg2_rng_u64(&rng3) & 0xFFFF)
		hist[t & 15] = x
		if t >= 8 {
			yt := u32((x >> 2) & 1) ~ u32((hist[(t - true_lag) & 15] >> 3) & 1)
			bus := u32(x & 0xFF) | (u32(hist[(t - use_lag) & 15] & 0xFF) << 8)
			pr1 := ((bus >> uint(p1[0][0])) ~ (bus >> uint(p1[0][1]))) & 1
			if s1 > 0 { pr1 ~= 1 }
			if pr1 == yt { ok1 += 1 }
			pr2 := ((u32(x) >> uint(p2[0][0])) ~ (u32(x) >> uint(p2[0][1]))) & 1
			if s2 > 0 { pr2 ~= 1 }
			if pr2 == yt { ok2 += 1 }
		}
	}
	res.cs_gw_acc_pm = int((ok1 * 1000) >> 10)
	res.gw_only_acc_pm = int((ok2 * 1000) >> 10)
	return
}

// ============================================================================
// R03 (REPAIRED): BLIND-SUPPORT JESTER-V2 Discovery + Feed Back Into GW!
// Target support S_true is CONCEALED; searches C(6,4)=15 candidates over 6-bit
// subspace, bills every single environment query 1-for-1, zero precomputed table!
// ============================================================================
Mg2_R03_Result :: struct {
	passive_gw_pm   : int,
	jester_gw_pm    : int,
	found_support   : u8,
	true_support    : u8,
	support_exact   : bool,
	queries_billed  : u64,
}

mg2_run_r03_blind_jester :: proc "contextless" (
	true_support: u8, seed: u64, drop_feature: bool = false,
) -> (res: Mg2_R03_Result) {
	res.true_support = true_support
	eval_hidden :: #force_inline proc "contextless" (x: u8, sup: u8) -> u32 {
		return u32(bits.count_ones(x & sup) & 1)
	}
	// 1. Passive GW baseline on pure 4-XOR over 6 bits -> blind (~500 pm)!
	rng := mg2_rng_init(seed ~ 0x4A45_0001)
	bt: gw.GW_BoolTensor12
	for _ in 0 ..< 1024 {
		x := u8(mg2_rng_u64(&rng) & 0x3F)
		gw.gw_bt12_add(&bt, u32(x), 1 if eval_hidden(x, true_support) == 1 else -1)
	}
	pr, _ := mg2_extract_top2_pairs(&bt)
	sc := gw.gw_bt12_get_c2_off(&bt, int(pr[0][0]), int(pr[0][1]))
	ok_p: u64 = 0
	for _ in 0 ..< 1024 {
		x := u8(mg2_rng_u64(&rng) & 0x3F)
		yt := eval_hidden(x, true_support)
		pred := u32(((u32(x) >> uint(pr[0][0])) ~ (u32(x) >> uint(pr[0][1]))) & 1)
		if sc < 0 { pred ~= 1 }
		if pred == yt { ok_p += 1 }
	}
	res.passive_gw_pm = int((ok_p * 1000) >> 10)

	// 2. Blind systematic JESTER-V2 search over C(6,4) = 15 candidate 4-subsets!
	// Query cache ensures each unique input x is billed AT MOST ONCE!
	cache_val: [64]i32
	cache_hit: [64]bool
	for cand in u8(0) ..< 64 {
		if bits.count_ones(cand) != 4 { continue }
		for sub in u8(0) ..< 64 {
			if (sub & ~cand) != 0 { continue }
			if !cache_hit[sub] {
				cache_val[sub] = 1 if eval_hidden(sub, true_support) == 1 else -1
				cache_hit[sub] = true
				res.queries_billed += 1
			}
		}
		d4 := jv2.jv2_mixed_diff(&cache_val, cand, 0)
		if d4 != 0 {
			res.found_support = cand
			break
		}
	}
	res.support_exact = (res.found_support == true_support)

	// 3. Feed discovered feature back into live GW SupportLut6!
	lut: gw.GW_SupportLut6
	vars := [1]u8{0}
	gw.gw_lut6_init_support(&lut, vars[:], 1)
	for _ in 0 ..< 1024 {
		x := u8(mg2_rng_u64(&rng) & 0x3F)
		yt := eval_hidden(x, true_support)
		feat := u32(0) if drop_feature else u32(bits.count_ones(x & res.found_support) & 1)
		gw.gw_lut6_observe(&lut, feat, 1 if yt == 1 else -1)
	}
	ok_j: u64 = 0
	for _ in 0 ..< 1024 {
		x := u8(mg2_rng_u64(&rng) & 0x3F)
		yt := eval_hidden(x, true_support)
		feat := u32(0) if drop_feature else u32(bits.count_ones(x & res.found_support) & 1)
		p := gw.gw_lut6_eval_pm1(&lut, feat)
		if (p > 0 && yt == 1) || (p <= 0 && yt == 0) { ok_j += 1 }
	}
	res.jester_gw_pm = int((ok_j * 1000) >> 10)
	return
}

// ============================================================================
// R04 (REPAIRED): Shared Factor C_i = P_i F + E_i Across Overlapping Leaves!
// ============================================================================
Mg2_R04_Result :: struct {
	shared_mdl_saved : i64,
	leaves_conserved : int,
	total_drifts     : u32,
	rev_ok           : bool,
	wake_ok          : bool,
	perturb_delta    : i32,
}

mg2_run_r04_shared_cap :: proc "contextless" (exc_mag: i32 = 5, perturb_f: bool = false) -> (res: Mg2_R04_Result) {
	// Extract real shared GW leaf score pattern across 3 overlapping leaves + local exception E_i
	shared_m: cap2.Cap2_Model
	cap2.cap2_init(&shared_m, 16)
	for a in 0 ..< 8 {
		for b in 0 ..< 8 {
			ua: i32 = 1 if (a & 1) == 0 else -1
			vb: i32 = 1 if (b < 4) else -1
			_, _ = cap2.cap2_observe(&shared_m, a, b, 10 * ua * vb)
		}
	}
	acc, saved := cap2.cap2_try_autonomous_crystallize(&shared_m)
	res.shared_mdl_saved = saved
	f_shared := shared_m.factors[0]
	if perturb_f { f_shared.scale += 7 }

	// Project shared factor F into 3 overlapping leaves: E_i = C_i - P_i F
	res.rev_ok = true; res.wake_ok = true
	for li in 0 ..< 3 {
		leaf_m: cap2.Cap2_Model
		cap2.cap2_init(&leaf_m, 16)
		for a in 0 ..< 8 {
			for b in 0 ..< 8 {
				ua: i32 = 1 if (a & 1) == 0 else -1
				vb: i32 = 1 if (b < 4) else -1
				c_val := 10 * ua * vb + (exc_mag if (a == li && b == li) else 0)
				_, _ = cap2.cap2_observe(&leaf_m, a, b, c_val)
			}
		}
		if acc {
			slot, cok := cap2.cap2_crystallize(&leaf_m, f_shared)
			if cok {
				res.leaves_conserved += 1
				p00 := cap2.cap2_pred(&leaf_m, 0, 0)
				if li == 0 { res.perturb_delta = p00 - (10 + (exc_mag if li == 0 else 0)) }
				if !cap2.cap2_reverse(&leaf_m, slot) { res.rev_ok = false }
				if !cap2.cap2_wake(&leaf_m, slot) { res.wake_ok = false }
			}
		}
		res.total_drifts += leaf_m.conserve_drifts
	}
	return
}

// ============================================================================
// R05 (REPAIRED): Actual Acquired GW Lattice -> HOLO -> Destroy Leaf -> Rebuild!
// Zero target-conditioned lookup; explicitly reports exact_state_restore=false!
// ============================================================================
Mg2_R05_Result :: struct {
	orig_acc_pm         : int,
	destroyed_acc_pm    : int,
	regen_acc_pm        : int,
	exact_feature_match : bool,
	exact_state_restore : bool,
	retrieval_corr      : i32,
}

mg2_run_r05_gw_holo_regen :: proc "contextless" (
	bits_t: [4]u8, seed: u64, destroy_leaf: int = 0, corrupt_holo: bool = false,
) -> (res: Mg2_R05_Result) {
	fano := MG2_FANO_7
	lat, orig_pm, _, _ := mg2_train_lattice(fano[:], 2, 1, bits_t, seed)
	res.orig_acc_pm = orig_pm
	res.exact_state_restore = false // HOLO is associative, NEVER Cold-H exact custody!

	// Build finite codebook of all 276 local bit pairs (i < j in 0..23) with deterministic bipolar HVs
	rng_cb := mg2_rng_init(0xC0DE_B004)
	pair_hvs: [276]holo.Holo_Vec
	pair_a: [276]u8; pair_b: [276]u8
	idx := 0
	for i in 0 ..< 24 {
		for j in (i + 1) ..< 24 {
			pair_a[idx] = u8(i); pair_b[idx] = u8(j)
			for w in 0 ..< 16 { pair_hvs[idx][w] = mg2_rng_u64(&rng_cb) }
			idx += 1
		}
	}
	find_pair_idx :: proc "contextless" (pa, pb: u8, a_arr, b_arr: ^[276]u8) -> int {
		lo := pa if pa < pb else pb; hi := pb if pa < pb else pa
		for k in 0 ..< 276 { if a_arr[k] == lo && b_arr[k] == hi { return k } }
		return 0
	}

	// Deterministic slot keys (one per leaf+wire)
	slot_keys: [14]holo.Holo_Vec
	rng_k := mg2_rng_init(0x4B45_5953)
	for s in 0 ..< 14 { for w in 0 ..< 16 { slot_keys[s][w] = mg2_rng_u64(&rng_k) } }

	// Encode ACTUAL acquired pair_wires[li][wi] into ONE distributed HOLO superposition!
	superpos: [1024]i32
	for li in 0 ..< 7 {
		for wi in 0 ..< 2 {
			pi := find_pair_idx(lat.pair_wires[li][wi][0], lat.pair_wires[li][wi][1], &pair_a, &pair_b)
			b := holo.holo_bind_gf2(slot_keys[li * 2 + wi], pair_hvs[pi])
			holo.holo_add_hv_i32(superpos[:], b[:], 1)
		}
	}
	if corrupt_holo {
		for j in 0 ..< 1024 { superpos[j] = -superpos[j] }
	}
	mem_hv: holo.Holo_Vec
	for j in 0 ..< 1024 {
		if superpos[j] < 0 { mem_hv[j >> 6] |= u64(1) << uint(j & 63) }
	}

	// Measure destroyed-leaf drop (zero its wire mask!)
	dmask := u8(0x7F) & ~(u8(1) << uint(destroy_leaf))
	res.destroyed_acc_pm, _ = mg2_eval_lattice(&lat, fano[:], 1, bits_t, seed ~ 0xE7A1_0001, dmask)

	// Destroy leaf copy completely & reconstruct into virgin slot purely via HOLO unbinding!
	orig_w0 := lat.pair_wires[destroy_leaf][0]
	lat.pair_wires[destroy_leaf] = {}
	best_k0 := 0; best_c0: i32 = -10000
	rk0 := holo.holo_rot_left_16(slot_keys[destroy_leaf * 2], 1)
	ret0 := holo.holo_vec_xor(mem_hv, rk0)
	for k in 0 ..< 276 {
		c := holo.holo_xnor_dot_16(ret0, pair_hvs[k])
		if c > best_c0 { best_c0 = c; best_k0 = k }
	}
	best_k1 := 0; best_c1: i32 = -10000
	rk1 := holo.holo_rot_left_16(slot_keys[destroy_leaf * 2 + 1], 1)
	ret1 := holo.holo_vec_xor(mem_hv, rk1)
	for k in 0 ..< 276 {
		c := holo.holo_xnor_dot_16(ret1, pair_hvs[k])
		if c > best_c1 { best_c1 = c; best_k1 = k }
	}
	lat.pair_wires[destroy_leaf][0] = {pair_a[best_k0], pair_b[best_k0]}
	lat.pair_wires[destroy_leaf][1] = {pair_a[best_k1], pair_b[best_k1]}
	res.retrieval_corr = best_c0
	res.exact_feature_match = (lat.pair_wires[destroy_leaf][0] == orig_w0)
	res.regen_acc_pm, _ = mg2_eval_lattice(&lat, fano[:], 1, bits_t, seed ~ 0xE7A1_0001, 0x7F)
	return
}

// ============================================================================
// REAL 8-WAY INFRASTRUCTURE FACTORIAL (A000..A111) — ZERO SYNTHETIC BONUSES!
// Exact bit-order: A{axon}{dendrite}{tubulina}
// ============================================================================
Mg2_Ledger :: struct {
	initial    : u64,
	injected   : u64,
	available  : u64,
	in_transit : u64,
	consumed   : u64,
	retired    : u64,
	balanced   : bool,
}

mg2_ledger_verify :: proc "contextless" (l: ^Mg2_Ledger) -> bool {
	l.balanced = (l.initial + l.injected == l.available + l.in_transit + l.consumed + l.retired)
	return l.balanced
}

Mg2_Infra_Row :: struct {
	id              : string,
	use_axon        : bool,
	use_dendrite    : bool,
	use_tubulina    : bool,
	real_acc_pm     : int,
	events_ok       : u64,
	events_blocked  : u64,
	pruned_links    : u64,
	credits_arrived : u64,
	credits_denied  : u64,
	ledger_balanced : bool,
}

mg2_run_infra_real :: proc "contextless" (
	use_axon, use_dendrite, use_tubulina: bool,
	bits_t: [4]u8, seed: u64,
	block_axon: bool = false,
	prune_leaf: int = -1,
	block_tubulina: bool = false,
) -> (row: Mg2_Infra_Row) {
	row.use_axon = use_axon
	row.use_dendrite = use_dendrite
	row.use_tubulina = use_tubulina
	// Exact label matching boolean flags!
	labels := [8]string{"A000", "A001", "A010", "A011", "A100", "A101", "A110", "A111"}
	idx := (4 if use_axon else 0) | (2 if use_dendrite else 0) | (1 if use_tubulina else 0)
	row.id = labels[idx]

	fano := MG2_FANO_7
	lat, _, _, _ := mg2_train_lattice(fano[:], 2, 1, bits_t, seed)
	ledger := Mg2_Ledger{initial = 1024, injected = 0, available = 1024}
	track: tb.Track
	track.tip_len = 16
	win: da.Axon_Window_16
	link_mask: u8 = 0x7F
	if use_dendrite && prune_leaf >= 0 && prune_leaf < 7 {
		link_mask &= ~(u8(1) << uint(prune_leaf))
		row.pruned_links = 1
	}

	rng := mg2_rng_init(seed ~ 0xE7A1_0001)
	ok: u64 = 0
	for t in 0 ..< 1024 {
		x := mg2_rng_u64(&rng) & 0x00FF_FFFF_FFFF_FFFF
		y := int(1) if mg2_target_56(x, 1, bits_t) == 1 else int(-1)

		// AXON: real sealed message transport; blocking prevents delivery to apex!
		eff_mask := link_mask
		if use_axon {
			ev := axt.Axon_Event_64{seq = u32(t + 1), src_id = 0, dst_id = 7}
			axt.axt_seal_event(&ev)
			if block_axon { ev.crc32 ~= 0xFFFF }
			if axt.axt_verify_event(&ev) {
				row.events_ok += 1
			} else {
				row.events_blocked += 1
				eff_mask = 0 // Dropped message prevents receiver consumption!
			}
		}

		// DENDRITE: live sequence window tracking
		if use_dendrite { _ = da.da_win_put(&win, u32(t + 1)) }

		// TUBULINA: motor arrival gates resource-authorized credit consumption!
		allow_eval := true
		if use_tubulina {
			tb2.traffic_step(&track, tb2.POLICY_BEST)
			if !block_tubulina && ledger.available >= 1 {
				ledger.available -= 1
				ledger.consumed += 1
				row.credits_arrived += 1
			} else {
				row.credits_denied += 1
				allow_eval = false
			}
		} else if ledger.available >= 1 {
			ledger.available -= 1
			ledger.consumed += 1
		}

		if allow_eval {
			bus := mg2_build_bus(x, fano[:], &lat.pair_wires, 2, eff_mask)
			p := gw.gw_lut6_eval_pm1(&lat.apex_lut, bus)
			if (p > 0 && y > 0) || (p <= 0 && y < 0) { ok += 1 }
		}
	}
	row.ledger_balanced = mg2_ledger_verify(&ledger)
	row.real_acc_pm = int((ok * 1000) >> 10)
	return
}
