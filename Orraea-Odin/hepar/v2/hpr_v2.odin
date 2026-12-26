package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import hpr "../src"

// Native Frontier Controllers vs P02 Failed Bandit (73,728 choices, exact same seeds 88000..88063!)
run_ctrl :: proc(mode: int) -> (wins_256: u32, means_x100: [4]i32, bf_x100: [4]i32) {
	// 0=p02_fail, 1=rand_eps_1_16, 2=shelf_anchor_mw, 3=hedge_disc_int, 4=always_shelf(fee=0), 5=drift_shelf
	periods := [4]int{0, 96, 8, 0}
	for si in 0 ..< 4 {
		per := periods[si]
		sum_l: i64 = 0; sum_bf: i64 = 0
		for st in 0 ..< 64 {
			rng_env := hpr.hpr_rng_seed(88000 + u64(st))
			rng_pol := hpr.hpr_rng_seed(99000 + u64(st))
			hist: [3][4]i32; hlen: [3]int; hpos: [3]int
			ewma_q4 := [3]i32{300 << 4, 240 << 4, 500 << 4}
			cnt: [3]int
			inc := 1
			cusum: i32 = 0
			logl_q12: [3]i32
			totals: [3]i32
			learner: i32 = 0
			for t in 0 ..< 288 {
				sel := 1
				fee: i32 = 1
				switch mode {
				case 0:
					if (t % 24) < 3 { sel = t % 24 }
					else {
						best_s := i32(1 << 30)
						for a in 0 ..< 3 {
							s: i32 = 0
							for k in 0 ..< hlen[a] { s += hist[a][k] }
							avg := (s * 12) / i32(hlen[a])
							if avg < best_s { best_s = avg; sel = a }
						}
					}
				case 1:
					if t < 3 { sel = t }
					else if (hpr.hpr_rng_u64(&rng_pol) & 15) == 0 { sel = hpr.hpr_rng_idx(&rng_pol, 3) }
					else {
						sel = 0
						if ewma_q4[1] < ewma_q4[sel] { sel = 1 }
						if ewma_q4[2] < ewma_q4[sel] { sel = 2 }
					}
				case 2:
					if (hpr.hpr_rng_u64(&rng_pol) & 31) == 0 { sel = hpr.hpr_rng_idx(&rng_pol, 3) }
					else {
						sel = 0
						if ewma_q4[1] < ewma_q4[sel] { sel = 1 }
						if ewma_q4[2] < ewma_q4[sel] { sel = 2 }
					}
				case 3:
					if t < 3 { sel = t }
					else {
						mn := min(logl_q12[0], min(logl_q12[1], logl_q12[2]))
						ws := [3]u32{
							hpr.hepar_pow2_neg_q16((logl_q12[0] - mn) >> 4),
							hpr.hepar_pow2_neg_q16((logl_q12[1] - mn) >> 4),
							hpr.hepar_pow2_neg_q16((logl_q12[2] - mn) >> 4),
						}
						tw := ws[0] + ws[1] + ws[2]
						pick := u32(hpr.hpr_rng_u64(&rng_pol) % u64(tw))
						if pick < ws[0] { sel = 0 }
						else if pick < ws[0] + ws[1] { sel = 1 }
						else { sel = 2 }
					}
				case 4:
					sel = 1; fee = 0
				case 5:
					if cusum >= 240 {
						if ewma_q4[1] > (400 << 4) { sel = 0 }
						else if ewma_q4[1] > (255 << 4) { sel = 2 }
						else { sel = 1 }
						cusum = 0
					} else {
						sel = inc
					}
				}
				wk: hpr.Hpr_World_Kind
				if per > 0 {
					blk := (t / per) % 3
					if blk == 0 { wk = .Spring }
					else if blk == 2 { wk = .Useless }
					else { wk = .Spring if (hpr.hpr_rng_u64(&rng_env) & 1) == 0 else .Useless }
				} else if si == 3 {
					wk = hpr.Hpr_World_Kind(hpr.hpr_rng_idx(&rng_env, 8))
				} else {
					wk = .Spring if (hpr.hpr_rng_u64(&rng_env) & 1) == 0 else .Useless
				}
				costs: [3]i32
				if wk == .Spring { costs = {190, 210, 1066} }
				else if wk == .Useless { costs = {588, 264, 218} }
				else {
					w := hpr.hpr_make_world(hpr.hpr_rng_u64(&rng_env) & 0x7FFFFFF, wk)
					costs = {hpr.hepar_run_policy(&w, .Direct).cost, hpr.hepar_run_policy(&w, .Shelf).cost, hpr.hepar_run_policy(&w, .Cheap).cost}
				}
				cs := costs[sel]
				hist[sel][hpos[sel]] = cs
				hpos[sel] = (hpos[sel] + 1) & 3
				if hlen[sel] < 4 { hlen[sel] += 1 }
				cnt[sel] += 1
				if cnt[sel] == 1 { ewma_q4[sel] = cs << 4 }
				else { ewma_q4[sel] += ((cs << 4) - ewma_q4[sel]) >> 2 }
				if mode == 3 {
					for a in 0 ..< 3 { logl_q12[a] = (logl_q12[a] * 7) >> 3 }
					logl_q12[sel] += cs << 1
				}
				if mode == 5 {
					diff := cs - (ewma_q4[inc] >> 4) - 20
					cusum = max(0, cusum + diff)
					if cnt[sel] >= 2 && ewma_q4[sel] < ewma_q4[inc] { inc = sel }
				}
				learner += cs + fee
				totals[0] += costs[0]; totals[1] += costs[1]; totals[2] += costs[2]
			}
			bf := min(totals[0], min(totals[1], totals[2]))
			if learner < bf { wins_256 += 1 }
			sum_l += i64(learner); sum_bf += i64(bf)
		}
		means_x100[si] = i32((sum_l * 100) / (64 * 288))
		bf_x100[si]    = i32((sum_bf * 100) / (64 * 288))
	}
	return wins_256, means_x100, bf_x100
}

main :: proc() {
	out_dir := os.args[1] if len(os.args) >= 2 else "."
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	w0, m0, bf := run_ctrl(0)
	w1, m1, _  := run_ctrl(1)
	w2, m2, _  := run_ctrl(2)
	w3, m3, _  := run_ctrl(3)
	w4, m4, _  := run_ctrl(4)
	w5, m5, _  := run_ctrl(5)
	ctrl_ns := time.duration_nanoseconds(time.tick_since(t0))

	// Section VII: Real 3-Way Regeneration & Equal-Byte (32 B) Archive Competition
	t1 := time.tick_now()
	rng := hpr.hpr_rng_seed(0x2026_1222_4850)
	perm := [8]u8{0, 1, 2, 3, 4, 5, 6, 7}
	for i := 7; i > 0; i -= 1 {
		j := hpr.hpr_rng_idx(&rng, i + 1)
		perm[i], perm[j] = perm[j], perm[i]
	}
	organs := [8][3]u8{{0,1,2},{0,1,3},{0,1,4},{0,1,5},{0,1,6},{0,1,7},{0,2,3},{0,2,4}}
	// State (32 B) vs Recipe (8x4 B) vs Exp (16/24 B)
	state_shift_ok: u32 = 0
	recipe_gauge_ok: u32 = 0
	for oi in 0 ..< 8 {
		o := organs[oi]
		orig := hpr.hepar_parity3_lut256(o[0], o[1], o[2])
		tgt  := hpr.hepar_lut256_permute_pins(orig, perm)
		if hpr.hepar_lut256_equal(orig, tgt) { state_shift_ok += 1 }
		rec  := hpr.hepar_parity3_lut256(perm[o[0]], perm[o[1]], perm[o[2]])
		if hpr.hepar_lut256_equal(rec, tgt) { recipe_gauge_ok += 1 }
	}
	exp_uniq: [4]u32; exp_ambig: [4]u32; exp_wrong: [4]u32
	nsamps := [4]int{8, 12, 16, 24}
	xs: [24]u8; ys: [24]u8
	for ni in 0 ..< 4 {
		ns := nsamps[ni]
		for oi in 0 ..< 8 {
			o := organs[oi]
			pa, pb, pc := perm[o[0]], perm[o[1]], perm[o[2]]
			tgt := hpr.hepar_parity3_lut256(pa, pb, pc)
			for _ in 0 ..< 16 {
				for s in 0 ..< ns {
					x := u8(hpr.hpr_rng_u64(&rng) & 0xFF)
					xs[s] = x
					ys[s] = hpr.hepar_parity3_eval(x, pa, pb, pc)
				}
				found, _, _, _, nm := hpr.hepar_regen_from_exp(xs[:ns], ys[:ns])
				if nm == 1 {
					if hpr.hepar_lut256_equal(found, tgt) { exp_uniq[ni] += 1 } else { exp_wrong[ni] += 1 }
				} else {
					exp_ambig[ni] += 1
				}
			}
		}
	}
	regen_ns := time.duration_nanoseconds(time.tick_since(t1))

	sb: strings.Builder; strings.builder_init(&sb)
	fmt.sbprintf(&sb, "{{\n")
	fmt.sbprintf(&sb, "  \"schema\": \"hepar-omega-v2-receipt-v1\",\n")
	fmt.sbprintf(&sb, "  \"campaign\": \"hepar-omega-v2\",\n")
	fmt.sbprintf(&sb, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"omega01_bandit_73728\": {{\n")
	fmt.sbprintf(&sb, "    \"best_fixed_x100\": [%d,%d,%d,%d],\n", bf[0], bf[1], bf[2], bf[3])
	fmt.sbprintf(&sb, "    \"p02_fail\": {{\"wins\": %d, \"means_x100\": [%d,%d,%d,%d]}},\n", w0, m0[0], m0[1], m0[2], m0[3])
	fmt.sbprintf(&sb, "    \"rand_eps_1_16\": {{\"wins\": %d, \"means_x100\": [%d,%d,%d,%d]}},\n", w1, m1[0], m1[1], m1[2], m1[3])
	fmt.sbprintf(&sb, "    \"shelf_anchor_mw\": {{\"wins\": %d, \"means_x100\": [%d,%d,%d,%d]}},\n", w2, m2[0], m2[1], m2[2], m2[3])
	fmt.sbprintf(&sb, "    \"hedge_disc_int\": {{\"wins\": %d, \"means_x100\": [%d,%d,%d,%d]}},\n", w3, m3[0], m3[1], m3[2], m3[3])
	fmt.sbprintf(&sb, "    \"always_shelf\": {{\"wins\": %d, \"means_x100\": [%d,%d,%d,%d]}},\n", w4, m4[0], m4[1], m4[2], m4[3])
	fmt.sbprintf(&sb, "    \"drift_shelf\": {{\"wins\": %d, \"means_x100\": [%d,%d,%d,%d]}}\n", w5, m5[0], m5[1], m5[2], m5[3])
	fmt.sbprintf(&sb, "  }},\n")
	fmt.sbprintf(&sb, "  \"omega02_equal32b_regen\": {{\n")
	fmt.sbprintf(&sb, "    \"state_shifted_no_gauge_8\": %d,\n", state_shift_ok)
	fmt.sbprintf(&sb, "    \"recipe_8x4b_with_gauge_8\": %d,\n", recipe_gauge_ok)
	fmt.sbprintf(&sb, "    \"exp_8_12_16_24_uniq128\": [%d,%d,%d,%d],\n", exp_uniq[0], exp_uniq[1], exp_uniq[2], exp_uniq[3])
	fmt.sbprintf(&sb, "    \"exp_8_12_16_24_ambig128\": [%d,%d,%d,%d],\n", exp_ambig[0], exp_ambig[1], exp_ambig[2], exp_ambig[3])
	fmt.sbprintf(&sb, "    \"exp_8_12_16_24_wrong128\": [%d,%d,%d,%d]\n", exp_wrong[0], exp_wrong[1], exp_wrong[2], exp_wrong[3])
	fmt.sbprintf(&sb, "  }}\n")
	fmt.sbprintf(&sb, "}}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\HPR-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bb: strings.Builder; strings.builder_init(&bb)
	fmt.sbprintf(&bb, "suite,elapsed_ns\n")
	fmt.sbprintf(&bb, "bandit_5ctrls_73728,%d\n", ctrl_ns)
	fmt.sbprintf(&bb, "regen_3way_equal32b,%d\n", regen_ns)
	_ = os.write_entire_file(fmt.tprintf("%s\\HPR-V2-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bb))

	fmt.printf("HPR_V2_DONE w=%d/%d/%d/%d/%d/%d regen_st=%d/8 rec=%d/8 exp_uniq=[%d,%d,%d,%d] wrong=[%d,%d,%d,%d]\n",
		w0, w1, w2, w3, w4, w5, state_shift_ok, recipe_gauge_ok,
		exp_uniq[0], exp_uniq[1], exp_uniq[2], exp_uniq[3],
		exp_wrong[0], exp_wrong[1], exp_wrong[2], exp_wrong[3])
}
