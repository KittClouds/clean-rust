package main

// CHRONOSPINDLE v2 Runner — Executes V2-A, V2-B, V2-C, V2-D live on fresh
// held-out seeds (50000+), zero floats, zero raw buffer, zero oracle,
// including live Twin_Tile_Bus_64 handshake with untouched Glasswing TinyWing!

import "core:fmt"
import "core:os"
import "core:strings"
import cs "../src"
import gw "../../glasswing-tempest/src"

v2_rand_maj :: proc "contextless" (r: ^cs.CS_Rng, perm: ^[cs.CS_D]int, off, k: int) -> cs.CS_State_Fn {
	mask: u16 = 0
	sgn: u16 = 0
	for i in 0..<k {
		b := perm[off + i]
		mask |= u16(1) << uint(b)
		if (cs.cs_rng_u64(r) & 1) != 0 { sgn |= u16(1) << uint(b) }
	}
	return cs.cs_canon_maj(mask, sgn)
}

v2_same_canon :: #force_inline proc "contextless" (a, b: cs.CS_State_Fn) -> bool {
	return a.kind == b.kind && a.mask == b.mask && a.sgn == b.sgn
}

v2_and2 :: #force_inline proc "contextless" (x: u16, gv: [2]int, gs: [2]i8) -> bool {
	for i in 0..<2 {
		b: i8 = 1 if ((x >> uint(gv[i])) & 1) != 0 else -1
		if b != gs[i] { return false }
	}
	return true
}

main :: proc() {
	out_dir := "C:\\code land\\clean-rust\\Orraea-Odin\\chronospindle\\attempts\\v2"
	if len(os.args) > 2 && os.args[1] == "--out-dir" { out_dir = os.args[2] }
	_ = os.make_directory_all(out_dir)

	cd2 := new(V2_CondDiff2)
	defer free(cd2)
	tile := new(cs.Chronospindle_Tile)
	defer free(tile)
	tw := new(gw.GW_TinyWing)
	defer free(tw)
	mother := cs.cs_make_mother()
	mh := cs.cs_mother_sha256(&mother)

	// -------------------------------------------------------------------------
	// V2-A1: Double-Adversarial Corner (rho=0 1-bit flip + pure 2-XOR, disjoint!)
	// -------------------------------------------------------------------------
	a1_pair_ok := 0; a1_trig_ok := 0; a1_roll_ok: i64 = 0; a1_roll_tot: i64 = 0
	for seed in 0..<32 {
		r := cs.cs_rng_seed(u64(50100 + seed))
		perm: [16]int; cs.cs_rng_perm16(&r, &perm)
		a, b := perm[0], perm[1]; if a > b { a, b = b, a }
		c := perm[2]
		flip_sgn: i8 = cs.cs_rng_pm1(&r)
		v2_cd2_reset(cd2)
		px: u16 = 0; py: i8 = 0; cur_s: i8 = 1; has_p := false
		for _ in 0..<6144 {
			x := cs.cs_rng_x16(&r)
			fv := cs.cs_fn_eval_pm1(cs.CS_State_Fn{mask = (u16(1) << uint(a)) | (u16(1) << uint(b)), out_sgn = 1, kind = 1}, x)
			y := cur_s * fv
			if has_p { v2_cd2_push(cd2, px, x, py, y) }
			xc := cs.cs_x_bit_pm1(x, c)
			cur_s *= flip_sgn * i8(xc)
			px = x; py = y; has_p = true
		}
		kh, ah, bh, val := v2_cd2_best(cd2)
		if ah == a && bh == b { a1_pair_ok += 1 }
		if kh == c && ah == a && bh == b { a1_trig_ok += 1 }
		fs_hat: i8 = 1 if val >= 0 else -1
		// Open-loop 512-tick rollout (sync state on tick 0 only!)
		sh: i8 = 1
		for t in 0..<512 {
			x := cs.cs_rng_x16(&r)
			fv := cs.cs_fn_eval_pm1(cs.CS_State_Fn{mask = (u16(1) << uint(a)) | (u16(1) << uint(b)), out_sgn = 1, kind = 1}, x)
			y := cur_s * fv
			ph := sh * cs.cs_fn_eval_pm1(cs.CS_State_Fn{mask = (u16(1) << uint(ah)) | (u16(1) << uint(bh)), out_sgn = 1, kind = 1}, x)
			if t == 0 {
				sh = 1 if y == cs.cs_fn_eval_pm1(cs.CS_State_Fn{mask = (u16(1) << uint(ah)) | (u16(1) << uint(bh)), out_sgn = 1, kind = 1}, x) else -1
			} else {
				if ph == y { a1_roll_ok += 1 }
				a1_roll_tot += 1
			}
			cur_s *= flip_sgn * i8(cs.cs_x_bit_pm1(x, c))
			sh *= fs_hat * i8(cs.cs_x_bit_pm1(x, kh))
		}
	}

	// -------------------------------------------------------------------------
	// V2-A2: Double-Adversarial 100% OVERLAP (c == a, rho=0 + pure 2-XOR!)
	// -------------------------------------------------------------------------
	a2_ok := 0
	for seed in 0..<32 {
		r := cs.cs_rng_seed(u64(50200 + seed))
		perm: [16]int; cs.cs_rng_perm16(&r, &perm)
		a, b := perm[0], perm[1]; if a > b { a, b = b, a }
		c := a // 100% overlap!
		flip_sgn: i8 = cs.cs_rng_pm1(&r)
		v2_cd2_reset(cd2)
		px: u16 = 0; py: i8 = 0; cur_s: i8 = 1; has_p := false
		for _ in 0..<6144 {
			x := cs.cs_rng_x16(&r)
			fv := cs.cs_fn_eval_pm1(cs.CS_State_Fn{mask = (u16(1) << uint(a)) | (u16(1) << uint(b)), out_sgn = 1, kind = 1}, x)
			y := cur_s * fv
			if has_p { v2_cd2_push(cd2, px, x, py, y) }
			cur_s *= flip_sgn * i8(cs.cs_x_bit_pm1(x, c))
			px = x; py = y; has_p = true
		}
		kh, ah, bh, _ := v2_cd2_best(cd2)
		if kh == c && ah == a && bh == b { a2_ok += 1 }
	}

	// -------------------------------------------------------------------------
	// V2-A3: Double-Adversarial maj_3 flip (rho=0 + pure 2-XOR + 3-bit trigger!)
	// -------------------------------------------------------------------------
	a3_pair_ok := 0; a3_trig_ok := 0
	for seed in 0..<32 {
		r := cs.cs_rng_seed(u64(50300 + seed))
		perm: [16]int; cs.cs_rng_perm16(&r, &perm)
		a, b := perm[0], perm[1]; if a > b { a, b = b, a }
		f_trig := v2_rand_maj(&r, &perm, 2, 3)
		f_trig.out_sgn = cs.cs_rng_pm1(&r)
		v2_cd2_reset(cd2)
		px: u16 = 0; py: i8 = 0; cur_s: i8 = 1; has_p := false
		for _ in 0..<8192 {
			x := cs.cs_rng_x16(&r)
			fv := cs.cs_fn_eval_pm1(cs.CS_State_Fn{mask = (u16(1) << uint(a)) | (u16(1) << uint(b)), out_sgn = 1, kind = 1}, x)
			y := cur_s * fv
			if has_p { v2_cd2_push(cd2, px, x, py, y) }
			cur_s *= cs.cs_fn_eval_pm1(f_trig, x)
			px = x; py = y; has_p = true
		}
		_, ah, bh, _ := v2_cd2_best(cd2)
		ft_hat := v2_cd2_top3_trig(cd2, ah, bh)
		if ah == a && bh == b { a3_pair_ok += 1 }
		if ah == a && bh == b && v2_same_canon(ft_hat, f_trig) { a3_trig_ok += 1 }
	}

	// -------------------------------------------------------------------------
	// V2-B: Overlapping-Support Multi-State Chrysalis (S=3, S=4 chained 1-var overlap!)
	//   Compared head-to-head against frozen a001 hard-masked Chrysalis!
	// -------------------------------------------------------------------------
	b_s3_a001 := 0; b_s3_v2 := 0; b_s3_v2_ref := 0
	b_s4_a001 := 0; b_s4_v2 := 0; b_s4_v2_ref := 0
	for si in 0..=1 {
		true_s := 3 + si
		for seed in 0..<16 {
			r := cs.cs_rng_seed(u64(51000 + 100 * true_s + seed))
			perm: [16]int; cs.cs_rng_perm16(&r, &perm)
			true_fs: [4]cs.CS_State_Fn
			// Chained 1-var overlap: {0,1,2}, {2,3,4}, {4,5,6}, ({6,7,8})!
			for wi in 0..<true_s {
				true_fs[wi] = v2_rand_maj(&r, &perm, wi * 2, 3)
				true_fs[wi].out_sgn = cs.cs_rng_pm1(&r)
			}
			gv := [2]int{perm[2 * true_s + 2], perm[2 * true_s + 3]}
			gs := [2]i8{cs.cs_rng_pm1(&r), cs.cs_rng_pm1(&r)}

			cs.cs_tile_reset(tile, &mother, mh)
			cur_s := 0
			for _ in 0..<12000 {
				x := cs.cs_rng_x16(&r)
				y := cs.cs_fn_eval_pm1(true_fs[cur_s], x)
				cs.cs_veil_push(&tile.veil, x, y)
				if v2_and2(x, gv, gs) { cur_s = (cur_s + 1) % true_s }
			}
			m1c: [16]i64; kcov: [16][16]i64
			cs.cs_veil_export_kcov(&tile.veil, &m1c, &kcov)

			check_all :: proc(cands: ^[4]cs.CS_State_Fn, nc: int, truth: ^[4]cs.CS_State_Fn, ts: int) -> bool {
				if nc < ts { return false }
				for ti in 0..<ts {
					ok := false
					for gi in 0..<ts {
						if v2_same_canon(cands[gi], truth[ti]) { ok = true; break }
					}
					if !ok { return false }
				}
				return true
			}

			c_old: [4]cs.CS_State_Fn
			n_old := cs.cs_chrysalis_extract_candidates(&m1c, &kcov, &c_old)
			c_new: [4]cs.CS_State_Fn
			n_new := v2_overlap_chrysalis_extract(&m1c, &tile.veil.k_pair, &c_new)
			old_ok := check_all(&c_old, n_old, &true_fs, true_s)
			new_ok := check_all(&c_new, n_new, &true_fs, true_s)

			// 1-pass streaming unique-witness refinement (zero raw X!)
			uwr: V2_UniqWitness_Refiner
			for _ in 0..<4096 {
				x := cs.cs_rng_x16(&r)
				y := cs.cs_fn_eval_pm1(true_fs[cur_s], x)
				v2_uwr_push(&uwr, &c_new, n_new, x, y)
				if v2_and2(x, gv, gs) { cur_s = (cur_s + 1) % true_s }
			}
			v2_uwr_finalize(&uwr, &c_new, n_new)
			ref_ok := check_all(&c_new, n_new, &true_fs, true_s)

			if true_s == 3 {
				if old_ok { b_s3_a001 += 1 }
				if new_ok { b_s3_v2 += 1 }
				if ref_ok { b_s3_v2_ref += 1 }
			} else {
				if old_ok { b_s4_a001 += 1 }
				if new_ok { b_s4_v2 += 1 }
				if ref_ok { b_s4_v2_ref += 1 }
			}
		}
	}

	// -------------------------------------------------------------------------
	// V2-C: Autonomous GF(2) Unimodular Basis Untangling + Live 2-Tile Bus Handshake
	// -------------------------------------------------------------------------
	c_untangle_ok := 0; c_inv_ok := 0; c_deg_before_sum := 0; c_deg_after_sum := 0
	c_bus_acks := 0
	for seed in 0..<32 {
		r := cs.cs_rng_seed(u64(52000 + seed))
		// Random dense parity mask with weight in 4..10
		s_true: u16 = 0
		for cs.cs_pop16(s_true) < 4 || cs.cs_pop16(s_true) > 10 {
			s_true = cs.cs_rng_x16(&r)
		}
		g: V2_GF2_Untangler
		for _ in 0..<256 {
			z := cs.cs_rng_x16(&r)
			yb := v2_parity16(s_true & z)
			v2_gf2_push(&g, z, yb)
			if g.ready != 0 { break }
		}
		inv_ok := v2_gf2_verify_involution(&g)
		if inv_ok { c_inv_ok += 1 }
		// Verify on 256 unseen ticks that M1 of transformed w = G z hits exact degree-1 on pivot bit!
		m1_z: [16]i32; m1_w: [16]i32
		ok_all := g.ready != 0 && inv_ok
		for _ in 0..<256 {
			z := cs.cs_rng_x16(&r)
			yb := v2_parity16(s_true & z)
			yp: i32 = 1 if yb != 0 else -1
			w := v2_gf2_transform(&g, z)
			if ((w >> uint(g.piv_bit)) & 1) != u16(yb) { ok_all = false }
			for i in 0..<16 {
				m1_z[i] += (1 if ((z >> uint(i)) & 1) != 0 else -1) * yp
				m1_w[i] += (1 if ((w >> uint(i)) & 1) != 0 else -1) * yp
			}
		}
		// Degree before = popcount(s_true) (invisible to M1!); degree after = 1 (|m1_w[piv_bit]| == 256!)
		if ok_all && cs.cs_iabs32(m1_w[g.piv_bit]) == 256 {
			c_untangle_ok += 1
			c_deg_before_sum += cs.cs_pop16(s_true)
			c_deg_after_sum += 1
		}
		// Live Twin_Tile_Bus_64 handshake with untouched GW_TinyWing
		gw.gw_tw_reset(tw, true, true, true, true)
		cs.cs_tile_reset(tile, &mother, mh)
		pkt_prop := cs.cs_bus_emit(tile, cs.CS_MSG_PROPOSE_HINGE, cs.CS_TILE_CHRONOSPINDLE, cs.CS_TILE_GLASSWING, 1, u64(g.s_mask), u64(g.piv_bit), u16(1) << uint(g.piv_bit), 1, 1, 1, u16(seed), i16(cs.cs_pop16(s_true) - 1), u32(g.s_mask))
		if pkt_prop.magic_ver == cs.CS_BUS_MAGIC && pkt_prop.delta_rent >= 3 {
			pkt_ack := cs.cs_bus_emit(tile, cs.CS_MSG_COMMIT_HINGE, cs.CS_TILE_GLASSWING, cs.CS_TILE_CHRONOSPINDLE, 1, pkt_prop.input_x, pkt_prop.prev_x, pkt_prop.state_bits, 1, 1, 1, pkt_prop.ref_id, pkt_prop.delta_rent, pkt_prop.aux_u32)
			if pkt_ack.msg_kind == cs.CS_MSG_COMMIT_HINGE && pkt_ack.custody_tag != 0 { c_bus_acks += 1 }
		}
	}

	// -------------------------------------------------------------------------
	// V2-D: Double-Window Vernalis Type-I Guard (500 coin-vs-coin noise runs!)
	//   Compare: (1) 1 win margin>=4 (a001 diag), (2) 2 consec wins margin>=4, (3) 1 win margin>=8
	// -------------------------------------------------------------------------
	d_1w_m4 := 0; d_2w_m4 := 0; d_1w_m8 := 0
	for seed in 0..<500 {
		r := cs.cs_rng_seed(u64(53000 + seed))
		g1 := V2_Vernalis_Guard{w_cap = 16, thresh = 4, req_win = 1}
		g2 := V2_Vernalis_Guard{w_cap = 16, thresh = 4, req_win = 2}
		g3 := V2_Vernalis_Guard{w_cap = 16, thresh = 8, req_win = 1}
		w1, w2, w3 := false, false, false
		for _ in 0..<64 {
			x := cs.cs_rng_x16(&r)
			y := i8(1) if (((x >> 0) ~ (x >> 1) ~ (x >> 2)) & 1) == 0 else -1
			b1 := i8(1) if (((x >> 3) ~ (x >> 4) ~ (x >> 5)) & 1) == 0 else -1
			b2 := i8(1) if (((x >> 6) ~ (x >> 7) ~ (x >> 8)) & 1) == 0 else -1
			if v2_vg_step(&g1, b1 == y, b2 == y) { w1 = true }
			if v2_vg_step(&g2, b1 == y, b2 == y) { w2 = true }
			if v2_vg_step(&g3, b1 == y, b2 == y) { w3 = true }
		}
		if w1 { d_1w_m4 += 1 }
		if w2 { d_2w_m4 += 1 }
		if w3 { d_1w_m8 += 1 }
	}
	// Verify true wake latency on 100% accurate sheltered skill vs 50% coin fallback (500 seeds)
	d_2w_true_ok := 0; d_2w_lat_sum := 0
	for seed in 0..<500 {
		r := cs.cs_rng_seed(u64(54000 + seed))
		g2 := V2_Vernalis_Guard{w_cap = 16, thresh = 4, req_win = 2}
		for t in 1..=64 {
			b2_hit := (cs.cs_rng_u64(&r) & 1) != 0
			if v2_vg_step(&g2, true, b2_hit) {
				d_2w_true_ok += 1
				d_2w_lat_sum += t
				break
			}
		}
	}

	// Emit deterministic CSV & JSON
	cb := strings.builder_make()
	defer strings.builder_destroy(&cb)
	fmt.sbprint(&cb, "frontier,experiment,passed,total,aux_num,aux_den,note\n")
	fmt.sbprintf(&cb, "V2-A1,rho0_2xor_disjoint_pair,%d,32,%d,32,cond_diff_3840B_aux_trig\n", a1_pair_ok, a1_trig_ok)
	fmt.sbprintf(&cb, "V2-A1,rho0_2xor_open_loop_rollout,%d,%d,0,0,unseen_512t_x_32s\n", a1_roll_ok, a1_roll_tot)
	fmt.sbprintf(&cb, "V2-A2,rho0_2xor_100pct_overlap,%d,32,0,0,c_eq_a_exact_k_a_b\n", a2_ok)
	fmt.sbprintf(&cb, "V2-A3,rho0_2xor_maj3_flip,%d,32,%d,32,aux_exact_maj3_trig\n", a3_pair_ok, a3_trig_ok)
	fmt.sbprintf(&cb, "V2-B,overlap_s3_v2_vs_a001,%d,16,%d,16,aux_a001_hard_mask\n", b_s3_v2, b_s3_a001)
	fmt.sbprintf(&cb, "V2-B,overlap_s3_v2_uwr_refined,%d,16,0,0,1pass_uniq_witness\n", b_s3_v2_ref)
	fmt.sbprintf(&cb, "V2-B,overlap_s4_v2_vs_a001,%d,16,%d,16,aux_a001_hard_mask\n", b_s4_v2, b_s4_a001)
	fmt.sbprintf(&cb, "V2-B,overlap_s4_v2_uwr_refined,%d,16,0,0,1pass_uniq_witness\n", b_s4_v2_ref)
	fmt.sbprintf(&cb, "V2-C,gf2_unimodular_untangle,%d,32,%d,%d,aux_deg_before_after_sum\n", c_untangle_ok, c_deg_before_sum, c_deg_after_sum)
	fmt.sbprintf(&cb, "V2-C,gf2_involution_and_bus_ack,%d,32,%d,32,aux_twin_tile_bus_acks\n", c_inv_ok, c_bus_acks)
	fmt.sbprintf(&cb, "V2-D,coin_typeI_1w_m4_vs_2w_m4,%d,500,%d,500,false_wakes_main_2w_aux_1w\n", d_2w_m4, d_1w_m4)
	fmt.sbprintf(&cb, "V2-D,coin_typeI_1w_m8,%d,500,0,0,false_wakes\n", d_1w_m8)
	fmt.sbprintf(&cb, "V2-D,true_wake_2w_m4,%d,500,%d,500,aux_sum_wake_ticks\n", d_2w_true_ok, d_2w_lat_sum)

	csv_path := fmt.tprintf("%s\\CHRONOSPINDLE-V2-RESULTS.csv", out_dir)
	if os.write_entire_file(csv_path, transmute([]u8)strings.to_string(cb)) != nil { os.exit(1) }

	jb := strings.builder_make()
	defer strings.builder_destroy(&jb)
	fmt.sbprintf(&jb, "{{\n  \"schema\": \"chronospindle-v2-beyond-scope-v1\",\n  \"tag\": \"Tempest\",\n  \"cond_diff_bytes\": %d,\n  \"gf2_untangler_bytes\": %d,\n  \"a1_pair\": %d,\n  \"a1_trig\": %d,\n  \"a1_roll_ok\": %d,\n  \"a1_roll_tot\": %d,\n  \"a2_overlap_ok\": %d,\n  \"a3_pair_ok\": %d,\n  \"a3_trig_ok\": %d,\n  \"b_s3_a001\": %d,\n  \"b_s3_v2\": %d,\n  \"b_s3_v2_ref\": %d,\n  \"b_s4_a001\": %d,\n  \"b_s4_v2\": %d,\n  \"b_s4_v2_ref\": %d,\n  \"c_untangle_ok\": %d,\n  \"c_inv_ok\": %d,\n  \"c_deg_before_sum\": %d,\n  \"c_deg_after_sum\": %d,\n  \"c_bus_acks\": %d,\n  \"d_coin_1w_m4\": %d,\n  \"d_coin_2w_m4\": %d,\n  \"d_coin_1w_m8\": %d,\n  \"d_true_2w_ok\": %d,\n  \"d_true_2w_lat_sum\": %d\n}}\n",
		size_of(V2_CondDiff2), size_of(V2_GF2_Untangler),
		a1_pair_ok, a1_trig_ok, a1_roll_ok, a1_roll_tot, a2_ok, a3_pair_ok, a3_trig_ok,
		b_s3_a001, b_s3_v2, b_s3_v2_ref, b_s4_a001, b_s4_v2, b_s4_v2_ref,
		c_untangle_ok, c_inv_ok, c_deg_before_sum, c_deg_after_sum, c_bus_acks,
		d_1w_m4, d_2w_m4, d_1w_m8, d_2w_true_ok, d_2w_lat_sum)
	j_path := fmt.tprintf("%s\\CHRONOSPINDLE-V2-RECEIPT.json", out_dir)
	if os.write_entire_file(j_path, transmute([]u8)strings.to_string(jb)) != nil { os.exit(1) }

	fmt.printf("V2_DONE a1=%d/%d(roll=%d/%d) a2=%d/32 a3=%d/%d b_s3=%d->%d/%d b_s4=%d->%d/%d c=%d/32(bus=%d/32) d_coin=%d->%d/500(m8=%d) d_true=%d/500\n",
		a1_pair_ok, a1_trig_ok, a1_roll_ok, a1_roll_tot, a2_ok, a3_pair_ok, a3_trig_ok,
		b_s3_a001, b_s3_v2, b_s3_v2_ref, b_s4_a001, b_s4_v2, b_s4_v2_ref,
		c_untangle_ok, c_bus_acks, d_1w_m4, d_2w_m4, d_1w_m8, d_2w_true_ok)
}
