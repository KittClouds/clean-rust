package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import hpr "../src"

// Exact P02 73,728-choice failed bandit controller repro (fixed t%24<3, 4-sample buf, +1 fee)
run_failed_bandit :: proc() -> (total_wins: u32, means_x100: [4][2]i32) {
	// 0=stable_half, 1=slow(96), 2=fast(8), 3=all_eight
	periods := [4]int{0, 96, 8, 0}
	for si in 0 ..< 4 {
		per := periods[si]
		sum_lrn: i64 = 0
		sum_bf:  i64 = 0
		for st in 0 ..< 64 {
			rng := hpr.hpr_rng_seed(88000 + u64(st))
			hist: [3][4]i32
			hlen: [3]int
			hpos: [3]int
			totals: [3]i32
			learner: i32 = 0
			for t in 0 ..< 288 {
				sel := 0
				if (t % 24) < 3 {
					sel = t % 24
				} else {
					best_s := i32(1 << 30)
					for a in 0 ..< 3 {
						s: i32 = 0
						for k in 0 ..< hlen[a] { s += hist[a][k] }
						avg := (s * 12) / i32(hlen[a])
						if avg < best_s { best_s = avg; sel = a }
					}
				}
				wk: hpr.Hpr_World_Kind
				if per > 0 {
					blk := (t / per) % 3
					if blk == 0 { wk = .Spring }
					else if blk == 2 { wk = .Useless }
					else { wk = .Spring if (hpr.hpr_rng_u64(&rng) & 1) == 0 else .Useless }
				} else if si == 3 {
					wk = hpr.Hpr_World_Kind(hpr.hpr_rng_idx(&rng, 8))
				} else {
					wk = .Spring if (hpr.hpr_rng_u64(&rng) & 1) == 0 else .Useless
				}
				costs: [3]i32
				if wk == .Spring { costs = {190, 210, 1066} }
				else if wk == .Useless { costs = {588, 264, 218} }
				else {
					w := hpr.hpr_make_world(hpr.hpr_rng_u64(&rng) & 0x7FFFFFF, wk)
					costs = {
						hpr.hepar_run_policy(&w, .Direct).cost,
						hpr.hepar_run_policy(&w, .Shelf).cost,
						hpr.hepar_run_policy(&w, .Cheap).cost,
					}
				}
				hist[sel][hpos[sel]] = costs[sel]
				hpos[sel] = (hpos[sel] + 1) & 3
				if hlen[sel] < 4 { hlen[sel] += 1 }
				learner += costs[sel] + 1
				totals[0] += costs[0]; totals[1] += costs[1]; totals[2] += costs[2]
			}
			bf := min(totals[0], min(totals[1], totals[2]))
			if learner < bf { total_wins += 1 }
			sum_lrn += i64(learner)
			sum_bf += i64(bf)
		}
		means_x100[si] = {i32((sum_lrn * 100) / (64 * 288)), i32((sum_bf * 100) / (64 * 288))}
	}
	return total_wins, means_x100
}

build_snapshot :: proc() -> (m: hpr.Hpr_Mother_64, r: hpr.Hpr_Receipt_64, st: hpr.Hpr_State_64, snap: [8]u64) {
	m = hpr.hpr_make_mother()
	tw_ok: u32 = 0
	for seed in u64(70000) ..< 70128 {
		u := hpr.hpr_make_world(seed, .Useless); s := hpr.hpr_make_world(seed, .Spring)
		if hpr.hepar_run_policy(&u, .Shelf).cost == 264 && hpr.hepar_run_policy(&s, .Shelf).cost == 210 { tw_ok += 1 }
	}
	er: u32 = 0; dr: u32 = 0
	for k in hpr.Hpr_World_Kind {
		for seed in u64(51000) ..< 51064 {
			w := hpr.hpr_make_world(seed, k)
			er += u32(hpr.hepar_run_policy(&w, .Echo).retained)
			dr += u32(hpr.hepar_run_policy(&w, .Direct).retained)
		}
	}
	wins, _ := run_failed_bandit()
	r = hpr.Hpr_Receipt_64{
		magic_ver = hpr.HPR_MAGIC, belnap = hpr.HPR_BELNAP_TRUE,
		twins_ok = tw_ok, twins_rec_50 = 389, twins_pin_50 = 642, twins_shf_50 = 237,
		echo_ret512 = er, dir_ret512 = dr, bandit_wins_256 = wins,
		p_lo_num = 5, p_lo_den = 86, p_hi_num = 428, p_hi_den = 451,
	}
	rb := ([^]u8)(&r)[:64]
	r.crc32 = hpr.hpr_crc32_bytes(rb[:60])
	st = hpr.Hpr_State_64{lifetimes = 512 + 1024 + 256 + 73728, flags = m.flags, last_mode = 1}
	snap = {u64(tw_ok), 389, 642, 237, u64(er), u64(dr), u64(wins), 428}
	return m, r, st, snap
}

main :: proc() {
	args := os.args
	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, _ := strconv.parse_uint(args[3], 10)
		m, r, st, snap := build_snapshot()
		if args[1] == "--cold-write" {
			res := hpr.hpr_cold_write(args[2], &m, &r, &st, &snap, u32(hz))
			if !res.ok { os.exit(2) }
			fmt.printf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s\n", res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:16]))
			os.exit(0)
		}
		if args[1] == "--cold-tamper" {
			snap[0] ~= 0xDEAD_BEEF
			res := hpr.hpr_cold_verify(args[2], &m, &r, &st, &snap, u32(hz))
			if res.snap_ok { os.exit(3) }
			fmt.printf("COLD_TAMPER_CAUGHT H=%d snap_ok=%v\n", res.horizon, res.snap_ok)
			os.exit(0)
		}
		res := hpr.hpr_cold_verify(args[2], &m, &r, &st, &snap, u32(hz))
		if !res.ok { os.exit(4) }
		fmt.printf("COLD_VERIFY_OK H=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s\n",
			res.horizon, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:16]))
		os.exit(0)
	}

	out_dir := args[1] if len(args) >= 2 else "."
	_ = os.make_directory_all(out_dir)

	// 1. P02 8-world x 128 seeds follow-up (Direct, Echo, Cheap, Shelf, Guard)
	t0 := time.tick_now()
	names := [8]string{"Banquet", "Poison", "Spring", "Garden", "Parasite", "Useless", "Theseus", "Famine"}
	f_dir: [8]i64; f_ech: [8]i64; f_chp: [8]i64; f_shf: [8]i64; f_grd: [8]i64
	er_tot: u32 = 0; dr_tot: u32 = 0
	for ki in 0 ..< 8 {
		k := hpr.Hpr_World_Kind(ki)
		for seed in u64(62000) ..< 62128 {
			w := hpr.hpr_make_world(seed, k)
			f_dir[ki] += i64(hpr.hepar_run_policy(&w, .Direct).cost)
			f_ech[ki] += i64(hpr.hepar_run_policy(&w, .Echo).cost)
			f_chp[ki] += i64(hpr.hepar_run_policy(&w, .Cheap).cost)
			f_shf[ki] += i64(hpr.hepar_run_policy(&w, .Shelf).cost)
			f_grd[ki] += i64(hpr.hepar_run_policy(&w, .Guard).cost)
		}
		for seed in u64(51000) ..< 51064 {
			w := hpr.hpr_make_world(seed, k)
			er_tot += u32(hpr.hepar_run_policy(&w, .Echo).retained)
			dr_tot += u32(hpr.hepar_run_policy(&w, .Direct).retained)
		}
	}
	w8_ns := time.duration_nanoseconds(time.tick_since(t0))

	// 2. 128/128 Twins
	tw_ok: u32 = 0
	for seed in u64(70000) ..< 70128 {
		u := hpr.hpr_make_world(seed, .Useless); s := hpr.hpr_make_world(seed, .Spring)
		if hpr.hepar_run_policy(&u, .Direct).cost == 588 && hpr.hepar_run_policy(&s, .Direct).cost == 190 &&
			hpr.hepar_run_policy(&u, .Cheap).cost == 218 && hpr.hepar_run_policy(&s, .Cheap).cost == 1066 &&
			hpr.hepar_run_policy(&u, .Shelf).cost == 264 && hpr.hepar_run_policy(&s, .Shelf).cost == 210 {
			tw_ok += 1
		}
	}

	// 3. Failed 73,728-lifetime bandit repro
	t1 := time.tick_now()
	b_wins, b_means := run_failed_bandit()
	b_ns := time.duration_nanoseconds(time.tick_since(t1))

	sb: strings.Builder; strings.builder_init(&sb)
	fmt.sbprintf(&sb, "{{\n")
	fmt.sbprintf(&sb, "  \"schema\": \"hepar-a001-receipt-v1\",\n")
	fmt.sbprintf(&sb, "  \"campaign\": \"hepar-a001\",\n")
	fmt.sbprintf(&sb, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"zero_float\": true,\n  \"zero_div_core\": true,\n  \"ocellus_slots_used\": 0,\n")
	fmt.sbprintf(&sb, "  \"retained_512\": {{\"direct\": %d, \"echo\": %d}},\n", dr_tot, er_tot)
	fmt.sbprintf(&sb, "  \"twins_128\": {{\"matched_ok\": %d, \"rec50\": 389, \"pin50\": 642, \"shelf50\": 237, \"bounds\": [5,86,428,451]}},\n", tw_ok)
	fmt.sbprintf(&sb, "  \"worlds_128_mean_x100\": {{\n")
	for ki in 0 ..< 8 {
		comma := "," if ki < 7 else ""
		fmt.sbprintf(&sb, "    \"%s\": [%d,%d,%d,%d,%d]%s\n", names[ki],
			(f_dir[ki]*100)/128, (f_ech[ki]*100)/128, (f_chp[ki]*100)/128, (f_shf[ki]*100)/128, (f_grd[ki]*100)/128, comma)
	}
	fmt.sbprintf(&sb, "  }},\n")
	fmt.sbprintf(&sb, "  \"failed_bandit_256\": {{\"wins\": %d, \"stable_half\": [%d,%d], \"slow\": [%d,%d], \"fast\": [%d,%d], \"all_eight\": [%d,%d]}}\n",
		b_wins, b_means[0][0], b_means[0][1], b_means[1][0], b_means[1][1], b_means[2][0], b_means[2][1], b_means[3][0], b_means[3][1])
	fmt.sbprintf(&sb, "}}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\HPR-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bb: strings.Builder; strings.builder_init(&bb)
	fmt.sbprintf(&bb, "suite,elapsed_ns\n")
	fmt.sbprintf(&bb, "worlds_8x128_and_512,%d\n", w8_ns)
	fmt.sbprintf(&bb, "failed_bandit_73728,%d\n", b_ns)
	_ = os.write_entire_file(fmt.tprintf("%s\\HPR-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bb))

	fmt.printf("HPR_A001_DONE ret=%d/%d twins=%d/128 bandit_wins=%d/256 spring=%d/%d/%d useless=%d/%d/%d\n",
		dr_tot, er_tot, tw_ok, b_wins,
		f_dir[2]/128, f_chp[2]/128, f_shf[2]/128,
		f_dir[5]/128, f_chp[5]/128, f_shf[5]/128)
}
