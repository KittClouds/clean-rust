package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import frg "../src"

gen_sigs :: proc(r: ^frg.Frg_Rng, k_hyp, n_addr: int, out: []u64) {
	mask := (~u64(0)) if n_addr >= 64 else ((u64(1) << uint(n_addr)) - 1)
	cnt := 0
	for cnt < k_hyp {
		s := frg.frg_rng_u64(r) & mask
		dup := false
		for i in 0 ..< cnt {
			if out[i] == s { dup = true; break }
		}
		if !dup {
			out[cnt] = s
			cnt += 1
		}
	}
}

run_id_trial :: proc(
	r:          ^frg.Frg_Rng,
	sigs:       []u64,
	n_hyp:      int,
	n_addr:     int,
	budget:     int,
	noise_pct:  int,
	hard_mode:  bool,
	rand_mode:  bool,
	use_div:    bool,
	stuck_addr: int,
	div_shift:  uint,
) -> (ok: int, h_hat: int, min_miss: i32, h_true: int) {
	h_true = int(frg.frg_rng_u64(r) % u64(n_hyp))
	tsig := sigs[h_true]
	miss: [64]i32
	visits: [64]i32
	quar: [64]u8
	mu_q8 := i32((noise_pct * 64 * 256) / 100)
	pen_q12 := frg.frg_pen_q12_from_mu(mu_q8)

	for _ in 0 ..< budget {
		a: int
		if rand_mode {
			a = int(frg.frg_rng_u64(r) % u64(n_addr))
		} else {
			a = frg.frg_soft_minimax_pick(sigs, miss[:], visits[:], quar[:], n_hyp, n_addr, pen_q12, div_shift, hard_mode, use_div, false)
		}
		y := (tsig >> uint(a)) & 1
		if a == stuck_addr {
			y ~= 1
		} else if noise_pct > 0 && frg.frg_rng_pct(r, noise_pct) {
			y ~= 1
		}
		visits[a] += 1
		bit := u64(1) << uint(a)
		for h in 0 ..< n_hyp {
			hb: u64 = 1 if (sigs[h] & bit) != 0 else 0
			if hb != y { miss[h] += 1 }
		}
	}
	h_hat = 0
	for h in 1 ..< n_hyp {
		if miss[h] < miss[h_hat] { h_hat = h }
	}
	min_miss = miss[h_hat]
	ok = 1 if h_hat == h_true else 0
	return
}

most_balanced_addr :: proc(sigs: []u64, n_hyp, n_addr: int) -> int {
	half := n_hyp / 2
	best_a := 0
	best_d := n_hyp + 1
	for a in 0 ..< n_addr {
		ones := 0
		bit := u64(1) << uint(a)
		for h in 0 ..< n_hyp {
			if (sigs[h] & bit) != 0 { ones += 1 }
		}
		d := ones - half; if d < 0 { d = -d }
		if d < best_d { best_d = d; best_a = a }
	}
	return best_a
}

build_cold_fixture :: proc(rc: frg.Frg_Receipt_64) -> (m: frg.Frg_Mother_64, r: frg.Frg_Receipt_64, st: frg.Frg_State_64, snap: [8]u64) {
	m = frg.frg_make_mother()
	r = rc
	r.checksum_crc32 = frg.frg_crc32_bytes(([^]u8)(&r)[:44])
	st = frg.Frg_State_64{vdc_clk = 512, mu_q8 = 1280, pen_q12 = i32(frg.FRG_PEN_MID_Q12), rng_state = 0x2026_1222}
	for i in 0 ..< 8 { snap[i] = 0x4652_0000_0000_0000 + u64(i * 211) }
	return
}

main :: proc() {
	args := os.args
	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, ok := strconv.parse_u64(args[3]); if !ok { os.exit(2) }
		rc_fix := frg.Frg_Receipt_64{
			magic_ver = frg.FRG_MAGIC, belnap = frg.FRG_BELNAP_TRUE,
			bug5_fp_dual_120 = 0, bug5_drift_30 = 30,
			bug6_inv_fix_50 = 50, bug6_sh50_fp_50 = 0,
			af2_n15_b16_soft = 113, af3_n15_true_fp = 0,
			bug8_stuck1_div = 111, af4_acc_bp = 9875, af4_queries = 536,
		}
		m, r, st, snap := build_cold_fixture(rc_fix)
		if args[1] == "--cold-write" {
			res := frg.frg_cold_write(args[2], &m, &r, &st, &snap, u32(hz))
			if !res.ok { os.exit(3) }
			fmt.printf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s\n", res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:16]))
			os.exit(0)
		} else if args[1] == "--cold-verify" {
			res := frg.frg_cold_verify(args[2], &m, &r, &st, &snap, u32(hz))
			if !res.ok { os.exit(4) }
			fmt.printf("COLD_VERIFY_OK H=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s\n", res.horizon, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:16]))
			os.exit(0)
		} else {
			bad_s := snap; bad_s[5] ~= 1
			res := frg.frg_cold_verify(args[2], &m, &r, &st, &bad_s, u32(hz))
			if res.ok { os.exit(5) }
			fmt.printf("COLD_TAMPER_CAUGHT H=%d snap_ok=%v\n", hz, res.snap_ok)
			os.exit(0)
		}
	}

	out_dir := args[1] if len(args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }

	// ---------------- Bug 5: Fixed-k vs Dual-Huber Frozen-Baseline CUSUM ----------------
	t0 := time.now()
	bases := [4]int{0, 2, 10, 18}
	fp_fl_120 := 0; fp_fh_120 := 0; fp_dual_120 := 0
	fp_dual_per: [4]int
	for bi in 0 ..< 4 {
		b := bases[bi]
		for tr in 0 ..< 30 {
			r := frg.frg_rng_seed(u64(10000 + b * 100 + tr))
			s_fl: i32 = 0; s_fh: i32 = 0
			cd: frg.Frg_Cusum_64
			frg.frg_cusum_init(&cd, i32((b * 64 * 256) / 100), 0, 0)
			h_fl := 0; h_fh := 0; h_d := 0
			for t in 0 ..< 200 {
				e := 64 if (t == 80 || t == 81) else frg.frg_pop64(frg.frg_rng_noise_word64(&r, b))
				if frg.frg_cusum_step_fixed(&s_fl, e, 5 * 256, 36 * 256) { h_fl = 1 }
				if frg.frg_cusum_step_fixed(&s_fh, e, 16 * 256, 36 * 256) { h_fh = 1 }
				if frg.frg_cusum_step_dual(&cd, e) != 0 { h_d = 1 }
			}
			fp_fl_120 += h_fl; fp_fh_120 += h_fh; fp_dual_120 += h_d; fp_dual_per[bi] += h_d
		}
	}
	calm18_fl_30 := 0
	for tr in 0 ..< 30 {
		r := frg.frg_rng_seed(u64(15000 + tr))
		s_fl: i32 = 0; h := 0
		for _ in 0 ..< 200 {
			e := frg.frg_pop64(frg.frg_rng_noise_word64(&r, 18))
			if frg.frg_cusum_step_fixed(&s_fl, e, 5 * 256, 36 * 256) { h = 1 }
		}
		calm18_fl_30 += h
	}
	drift_fl_30 := 0; drift_fh_30 := 0; drift_dual_30 := 0
	for tr in 0 ..< 30 {
		r := frg.frg_rng_seed(u64(20000 + tr))
		s_fl: i32 = 0; s_fh: i32 = 0
		cd: frg.Frg_Cusum_64; frg.frg_cusum_init(&cd, i32((2 * 64 * 256) / 100), 0, 0)
		h_fl := 0; h_fh := 0; h_d := 0
		for t in 0 ..< 192 {
			p := 2 if t < 64 else 12
			e := frg.frg_pop64(frg.frg_rng_noise_word64(&r, p))
			if frg.frg_cusum_step_fixed(&s_fl, e, 5 * 256, 36 * 256) && t >= 64 { h_fl = 1 }
			if frg.frg_cusum_step_fixed(&s_fh, e, 16 * 256, 36 * 256) && t >= 64 { h_fh = 1 }
			if frg.frg_cusum_step_dual(&cd, e) != 0 && t >= 64 { h_d = 1 }
		}
		drift_fl_30 += h_fl; drift_fh_30 += h_fh; drift_dual_30 += h_d
	}
	// 512t linear ramp 2%->34% (immediate relock baseline)
	ramp_det_30 := 0; ramp_post_fp_30 := 0
	for tr in 0 ..< 30 {
		r := frg.frg_rng_seed(u64(31000 + tr))
		cd: frg.Frg_Cusum_64; frg.frg_cusum_init(&cd, i32((2 * 64 * 256) / 100), 0, 1)
		det := 0
		for t in 0 ..< 512 {
			p := 2 + (t * 32) / 512
			e := frg.frg_pop64(frg.frg_rng_noise_word64(&r, p))
			if frg.frg_cusum_step_dual(&cd, e) != 0 { det = 1 }
		}
		ramp_det_30 += det
		fp := 0
		for _ in 0 ..< 100 {
			e := frg.frg_pop64(frg.frg_rng_noise_word64(&r, 34))
			if frg.frg_cusum_step_dual(&cd, e) != 0 { fp = 1 }
		}
		ramp_post_fp_30 += fp
	}
	ns_bug5 := u64(time.duration_nanoseconds(time.since(t0)))

	// ---------------- Bug 6: Excursion-Scoped Mirror vs recent4 ----------------
	inv_lag_50 := 0; inv_post_50 := 0; inv_fix_50 := 0; sh50_lag_50 := 0; sh50_fix_50 := 0
	for tr in 0 ..< 50 {
		r := frg.frg_rng_seed(u64(40000 + tr))
		cd: frg.Frg_Cusum_64; frg.frg_cusum_init(&cd, i32((2 * 64 * 256) / 100), 0, 0)
		hist: [4]int; bl := 0; bp := 0; fx := 0; first_al := true
		for t in 0 ..< 80 {
			e := frg.frg_pop64(frg.frg_rng_noise_word64(&r, 2)) if t < 64 else (64 - frg.frg_pop64(frg.frg_rng_noise_word64(&r, 2)))
			prev_r4 := hist[0] + hist[1] + hist[2] + hist[3]
			hist[t & 3] = e
			al := frg.frg_cusum_step_dual(&cd, e)
			if al == 3 && first_al {
				first_al = false
				if prev_r4 >= 4 * 48 { bl = 1 }
				if hist[0] + hist[1] + hist[2] + hist[3] >= 4 * 48 { bp = 1 }
				if frg.frg_check_mirror_excursion(cd.exc_sum_q8, cd.exc_cnt, frg.FRG_MIRROR_THRESH_Q8) { fx = 1 }
				cd.exc_sum_q8 = 0; cd.exc_cnt = 0
			}
		}
		inv_lag_50 += bl; inv_post_50 += bp; inv_fix_50 += fx

		frg.frg_cusum_init(&cd, i32((2 * 64 * 256) / 100), 0, 0)
		hist = {}; sbl := 0; sfx := 0; first_al = true
		for t in 0 ..< 80 {
			e := frg.frg_pop64(frg.frg_rng_noise_word64(&r, 2 if t < 64 else 50))
			prev_r4 := hist[0] + hist[1] + hist[2] + hist[3]
			hist[t & 3] = e
			al := frg.frg_cusum_step_dual(&cd, e)
			if al == 3 && first_al {
				first_al = false
				if prev_r4 >= 4 * 48 { sbl = 1 }
				if frg.frg_check_mirror_excursion(cd.exc_sum_q8, cd.exc_cnt, frg.FRG_MIRROR_THRESH_Q8) { sfx = 1 }
				cd.exc_sum_q8 = 0; cd.exc_cnt = 0
			}
		}
		sh50_lag_50 += sbl; sh50_fix_50 += sfx
	}

	// ---------------- Bug 7: AF2 (Hard vs Random vs Soft-Minimax V2) ----------------
	t1 := time.now()
	noises2 := [2]int{0, 15}
	budgets := [4]int{8, 12, 16, 20}
	af2_hard: [2][4]int; af2_rand: [2][4]int; af2_soft: [2][4]int
	sigs16: [16]u64
	for ni in 0 ..< 2 {
		np := noises2[ni]
		for bi in 0 ..< 4 {
			b := budgets[bi]
			for tr in 0 ..< 120 {
				r := frg.frg_rng_seed(u64(50000 + np * 1000 + b * 200 + tr))
				gen_sigs(&r, 16, 32, sigs16[:])
				oh, _, _, _ := run_id_trial(&r, sigs16[:], 16, 32, b, np, true, false, false, -1, 10)
				af2_hard[ni][bi] += oh
				r = frg.frg_rng_seed(u64(50000 + np * 1000 + b * 200 + tr))
				gen_sigs(&r, 16, 32, sigs16[:])
				or_, _, _, _ := run_id_trial(&r, sigs16[:], 16, 32, b, np, false, true, false, -1, 10)
				af2_rand[ni][bi] += or_
				r = frg.frg_rng_seed(u64(50000 + np * 1000 + b * 200 + tr))
				gen_sigs(&r, 16, 32, sigs16[:])
				os_, _, _, _ := run_id_trial(&r, sigs16[:], 16, 32, b, np, false, false, true, -1, 10)
				af2_soft[ni][bi] += os_
			}
		}
	}
	ns_af2 := u64(time.duration_nanoseconds(time.since(t1)))

	// ---------------- Bug 7: AF3 Split-Sample Disjoint 64-bit Verification ----------------
	noises3 := [3]int{0, 10, 15}
	af3_ttot: [3]int; af3_tfp_bug: [3]int; af3_tfp_fix: [3]int
	af3_wtot: [3]int; af3_wc_bug: [3]int; af3_wc_fix: [3]int; af3_nov: [3]int
	ver_w: [16]u64
	for ni in 0 ..< 3 {
		np := noises3[ni]
		mu_q8 := i32((np * 64 * 256) / 100)
		for tr in 0 ..< 120 {
			r := frg.frg_rng_seed(u64(60000 + np * 1000 + tr))
			gen_sigs(&r, 16, 32, sigs16[:])
			for h in 0 ..< 16 { ver_w[h] = frg.frg_rng_u64(&r) }
			_, hh, mm, ht := run_id_trial(&r, sigs16[:], 16, 32, 20, np, false, false, true, -1, 10)
			obs_v := ver_w[ht] ~ frg.frg_rng_noise_word64(&r, np)
			err_v := frg.frg_pop64(obs_v ~ ver_w[hh])
			eb := 1 if mm >= 3 else 0
			ef := 1 if frg.frg_split_sample_escalate(err_v, mu_q8) else 0
			if hh == ht {
				af3_ttot[ni] += 1; af3_tfp_bug[ni] += eb; af3_tfp_fix[ni] += ef
			} else {
				af3_wtot[ni] += 1; af3_wc_bug[ni] += eb; af3_wc_fix[ni] += ef
			}
			nov := frg.frg_rng_u64(&r) ~ frg.frg_rng_noise_word64(&r, np)
			if frg.frg_split_sample_escalate(frg.frg_pop64(nov ~ ver_w[hh]), mu_q8) { af3_nov[ni] += 1 }
		}
	}

	// ---------------- Bug 8: Single Stuck-Pin Sensor Fault ----------------
	b8_hard := 0; b8_nodiv := 0; b8_div := 0
	for tr in 0 ..< 120 {
		for md in 0 ..< 3 {
			r := frg.frg_rng_seed(u64(71000 + tr))
			gen_sigs(&r, 16, 32, sigs16[:])
			st_pin := most_balanced_addr(sigs16[:], 16, 32)
			ok, _, _, _ := run_id_trial(&r, sigs16[:], 16, 32, 20, 10, md == 0, false, md == 2, st_pin, 11)
			if md == 0 { b8_hard += ok } else if md == 1 { b8_nodiv += ok } else { b8_div += ok }
		}
	}

	// ---------------- AF4: Economy (Always vs Periodic32 vs Tile10, 20 seeds x 512t) ----------------
	t2 := time.now()
	af4_acc: [3]int; af4_q: [3]int
	seeds := 20
	for sd in 0 ..< seeds {
		for st in 0 ..< 3 {
			r := frg.frg_rng_seed(u64(80000 + sd * 37))
			sigs: [16]u64; vw: [16]u64
			gen_sigs(&r, 16, 32, sigs[:])
			for h in 0 ..< 16 { vw[h] = frg.frg_rng_u64(&r) }
			true_h := 0; cur_h := 0; inv_on := false; q_tot := 0; acc := 0
			cd: frg.Frg_Cusum_64; mu_q8 := i32((5 * 64 * 256) / 100)
			frg.frg_cusum_init(&cd, mu_q8, 0, 0)
			pen_q12 := frg.frg_pen_q12_from_mu(mu_q8)
			for t in 0 ..< 512 {
				if t == 128 { true_h = 5 }
				else if t == 256 { inv_on = !inv_on }
				else if t == 384 { true_h = 11; inv_on = false }
				if st == 0 || (st == 1 && (t & 31) == 0) {
					tsig := sigs[true_h] ~ ((~u64(0)) if inv_on else u64(0))
					miss: [16]i32; vis: [32]i32; qarr: [32]u8
					for _ in 0 ..< 12 {
						a := frg.frg_soft_minimax_pick(sigs[:], miss[:], vis[:], qarr[:], 16, 32, pen_q12, 10, false, true, false)
						y := (tsig >> uint(a)) & 1; if frg.frg_rng_pct(&r, 5) { y ~= 1 }
						q_tot += 1; vis[a] += 1; bit := u64(1) << uint(a)
						for h in 0 ..< 16 { if (u64(1) if (sigs[h] & bit) != 0 else u64(0)) != y { miss[h] += 1 } }
					}
					bhn := 0; bhm := 0
					for h in 1 ..< 16 {
						if miss[h] < miss[bhn] { bhn = h }
						if miss[h] > miss[bhm] { bhm = h }
					}
					cur_h = bhn if miss[bhn] <= (12 - miss[bhm]) else bhm
				} else if st == 2 {
					q_tot += 1
					tw := vw[true_h] ~ ((~u64(0)) if inv_on else u64(0))
					err := frg.frg_pop64(tw ~ frg.frg_rng_noise_word64(&r, 5) ~ vw[cur_h])
					al := frg.frg_cusum_step_dual(&cd, err)
					if al == 3 && frg.frg_check_mirror_excursion(cd.exc_sum_q8, cd.exc_cnt, frg.FRG_MIRROR_THRESH_Q8) {
						for h in 0 ..< 16 { vw[h] = ~vw[h]; sigs[h] = (~sigs[h]) & 0xFFFF_FFFF }
						cd.exc_sum_q8 = 0; cd.exc_cnt = 0
					} else if al != 0 {
						cd.exc_sum_q8 = 0; cd.exc_cnt = 0
						tsig := sigs[true_h] ~ ((~u64(0)) if inv_on else u64(0))
						miss: [16]i32; vis: [32]i32; qarr: [32]u8
						for _ in 0 ..< 12 {
							a := frg.frg_soft_minimax_pick(sigs[:], miss[:], vis[:], qarr[:], 16, 32, pen_q12, 10, false, true, false)
							y := (tsig >> uint(a)) & 1; if frg.frg_rng_pct(&r, 5) { y ~= 1 }
							q_tot += 1; vis[a] += 1; bit := u64(1) << uint(a)
							for h in 0 ..< 16 { if (u64(1) if (sigs[h] & bit) != 0 else u64(0)) != y { miss[h] += 1 } }
						}
						bh := 0; for h in 1 ..< 16 { if miss[h] < miss[bh] { bh = h } }
						cur_h = bh
					}
				}
				if cur_h == true_h { acc += 1 }
			}
			af4_acc[st] += acc; af4_q[st] += q_tot
		}
	}
	ns_af4 := u64(time.duration_nanoseconds(time.since(t2)))
	tot_t := seeds * 512

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"forage-a001-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"forage-a001\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	strings.write_string(&sb, "  \"zero_float\": true,\n")
	strings.write_string(&sb, "  \"zero_div_core\": true,\n")
	strings.write_string(&sb, "  \"ocellus_slots_used\": 0,\n")
	fmt.sbprintf(&sb, "  \"bug5_cusum\": {{\"fp_fixed_low_120\": %d, \"calm18_fixed_low_30\": %d, \"fp_fixed_high_120\": %d, \"fp_dual_120\": %d, \"fp_dual_per_base_30\": [%d,%d,%d,%d], \"drift_fixed_low_30\": %d, \"drift_fixed_high_30\": %d, \"drift_dual_30\": %d, \"ramp512_det_30\": %d, \"ramp512_post34_fp_30\": %d}},\n",
		fp_fl_120, calm18_fl_30, fp_fh_120, fp_dual_120, fp_dual_per[0], fp_dual_per[1], fp_dual_per[2], fp_dual_per[3],
		drift_fl_30, drift_fh_30, drift_dual_30, ramp_det_30, ramp_post_fp_30)
	fmt.sbprintf(&sb, "  \"bug6_mirror_50\": {{\"inv_recent4_lag1_bug\": %d, \"inv_recent4_post_note\": %d, \"inv_excursion_fix\": %d, \"sh50_recent4_lag1_fp\": %d, \"sh50_excursion_fp\": %d}},\n",
		inv_lag_50, inv_post_50, inv_fix_50, sh50_lag_50, sh50_fix_50)
	fmt.sbprintf(&sb, "  \"af2_120\": {{\"n0_hard\": [%d,%d,%d,%d], \"n0_rand\": [%d,%d,%d,%d], \"n0_soft\": [%d,%d,%d,%d], \"n15_hard\": [%d,%d,%d,%d], \"n15_rand\": [%d,%d,%d,%d], \"n15_soft\": [%d,%d,%d,%d]}},\n",
		af2_hard[0][0], af2_hard[0][1], af2_hard[0][2], af2_hard[0][3],
		af2_rand[0][0], af2_rand[0][1], af2_rand[0][2], af2_rand[0][3],
		af2_soft[0][0], af2_soft[0][1], af2_soft[0][2], af2_soft[0][3],
		af2_hard[1][0], af2_hard[1][1], af2_hard[1][2], af2_hard[1][3],
		af2_rand[1][0], af2_rand[1][1], af2_rand[1][2], af2_rand[1][3],
		af2_soft[1][0], af2_soft[1][1], af2_soft[1][2], af2_soft[1][3])
	fmt.sbprintf(&sb, "  \"af3_split64_120\": {{\"n0\": [%d,%d,%d,%d,%d,%d,%d], \"n10\": [%d,%d,%d,%d,%d,%d,%d], \"n15\": [%d,%d,%d,%d,%d,%d,%d]}},\n",
		af3_ttot[0], af3_tfp_bug[0], af3_tfp_fix[0], af3_wtot[0], af3_wc_bug[0], af3_wc_fix[0], af3_nov[0],
		af3_ttot[1], af3_tfp_bug[1], af3_tfp_fix[1], af3_wtot[1], af3_wc_bug[1], af3_wc_fix[1], af3_nov[1],
		af3_ttot[2], af3_tfp_bug[2], af3_tfp_fix[2], af3_wtot[2], af3_wc_bug[2], af3_wc_fix[2], af3_nov[2])
	fmt.sbprintf(&sb, "  \"bug8_stuck1_120\": {{\"hard\": %d, \"soft_nodiv\": %d, \"soft_div\": %d}},\n",
		b8_hard, b8_nodiv, b8_div)
	fmt.sbprintf(&sb, "  \"af4_economy_512t_20s\": {{\"always_acc_bp\": %d, \"always_q\": %d, \"periodic32_acc_bp\": %d, \"periodic32_q\": %d, \"tile10_acc_bp\": %d, \"tile10_q\": %d}}\n",
		(af4_acc[0]*10000)/tot_t, af4_q[0]/seeds,
		(af4_acc[1]*10000)/tot_t, af4_q[1]/seeds,
		(af4_acc[2]*10000)/tot_t, af4_q[2]/seeds)
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\FRG-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	fmt.sbprintf(&bsb, "suite,elapsed_ns\nbug5_cusum_blackout_drift_ramp,%d\naf2_soft_minimax_sweep,%d\naf4_economy_512t_20s,%d\n", ns_bug5, ns_af2, ns_af4)
	_ = os.write_entire_file(fmt.tprintf("%s\\FRG-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))
	fmt.printf("FRG_A001_DONE b5_fp=%d/120 b5_dr=%d/30 b6=%d/%d af2_n15_b16=%d/%d/%d b8=%d/%d/%d af4_bp=%d/%d/%d af4_q=%d/%d/%d\n",
		fp_dual_120, drift_dual_30, inv_fix_50, sh50_fix_50,
		af2_hard[1][2], af2_rand[1][2], af2_soft[1][2],
		b8_hard, b8_nodiv, b8_div,
		(af4_acc[0]*10000)/tot_t, (af4_acc[1]*10000)/tot_t, (af4_acc[2]*10000)/tot_t,
		af4_q[0]/seeds, af4_q[1]/seeds, af4_q[2]/seeds)
}
