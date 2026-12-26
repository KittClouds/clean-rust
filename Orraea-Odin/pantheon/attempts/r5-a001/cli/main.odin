package main

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import r5 "../src"
import ntt "../../../../ntt/src"
import sym "../../../../symphonia/src"

DEFAULT_OUT_DIR :: "C:\\orraea-odin-target\\pantheon\\runs\\r5-a001"

append_rec :: proc(buf: ^[dynamic]u8, ch: ^r5.R5_Chain, rec: ^r5.R5_Receipt_64) {
	r5.r5_receipt_seal(ch, rec)
	bytes := transmute([64]u8)rec^
	append(buf, ..bytes[:])
}

pct_ns :: proc(s: []i64, pct: int) -> i64 {
	if len(s) == 0 { return 0 }
	idx := (len(s) * pct) / 100
	if idx >= len(s) { idx = len(s) - 1 }
	return s[idx]
}

main :: proc() {
	args := os.args[1:]
	if len(args) >= 2 && args[0] == "--verify-snapshot" {
		ok, root, count := r5.r5_verify_chain_file(args[1])
		if !ok {
			fmt.eprintf("SNAPSHOT_VERIFY_FAIL path=%s count=%d root=0x%016x\n", args[1], count, root)
			os.exit(4)
		}
		fmt.printf("SNAPSHOT_VERIFY_OK path=%s count=%d root=0x%016x\n", args[1], count, root)
		os.exit(0)
	}

	out_dir := DEFAULT_OUT_DIR
	for i := 0; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir" { out_dir = args[i + 1] }
	}
	_ = os.make_directory(out_dir)

	ctx, ok := ntt.ctx_make(12)
	if !ok { fmt.eprintf("NTT_CTX_FAIL\n"); os.exit(2) }
	defer ntt.ctx_destroy(&ctx)

	scr := new(r5.R5_Discover_Scratch)
	defer free(scr)
	st_pool := make([]r5.R5_Stream_State, 4)
	defer delete(st_pool)

	ch := r5.R5_Chain{root = r5.R5_ORIGIN}
	recs: [dynamic]u8
	defer delete(recs)

	// =========================================================================
	// R5-G1 · Long-Horizon Discovery Matrix (W = 2048, 30 trials x 9 scenarios)
	// =========================================================================
	G1_N :: 30
	sc_names := [9]string{
		"single_long_clean", "single_long_noisy_20pct", "single_long_blackout160",
		"two_coprime_long", "short_plus_long_crt", "alias_2g_3g_trap",
		"pure_poisson_1_32", "pure_poisson_1_16", "too_long_p380",
	}
	sc_ok: [9]int
	sc_fp: [9]int
	sig: [r5.R5_W]i64

	for sc in 0 ..< 9 {
		for tr in 0 ..< G1_N {
			rng := r5.R5_Rng{0x5100_0000 + u64(sc) * 0x10000 + u64(tr) * 0x9e37_79b9}
			for i in 0 ..< r5.R5_W { sig[i] = 0 }
			switch sc {
			case 0: // single_long_clean
				p := 71 + int(r5.r5_rng_below(&rng, 180))
				off := int(r5.r5_rng_below(&rng, u32(p)))
				for t := off; t < r5.R5_W; t += p { sig[t] = 1 }
				res := r5.r5_ntt_discover_2048(&ctx, scr, sig[:])
				if res.found && int(res.period) == p && int(res.offset) == off { sc_ok[sc] += 1 }
				else if res.found { sc_fp[sc] += 1 }

			case 1: // single_long_noisy_20pct (20% dropout + 1/256 spurious pulse)
				p := 71 + int(r5.r5_rng_below(&rng, 150))
				off := int(r5.r5_rng_below(&rng, u32(p)))
				for t in 0 ..< r5.R5_W {
					if (t % p) == off {
						if r5.r5_rng_below(&rng, 100) >= 20 { sig[t] = 1 }
					} else if r5.r5_rng_below(&rng, 256) == 0 {
						sig[t] = 1
					}
				}
				res := r5.r5_ntt_discover_2048(&ctx, scr, sig[:])
				if res.found && int(res.period) == p { sc_ok[sc] += 1 }
				else if res.found { sc_fp[sc] += 1 }

			case 2: // single_long_blackout160
				p := 71 + int(r5.r5_rng_below(&rng, 150))
				off := int(r5.r5_rng_below(&rng, u32(p)))
				bo := 400 + int(r5.r5_rng_below(&rng, 1000))
				for t := off; t < r5.R5_W; t += p {
					if t < bo || t >= bo + 160 { sig[t] = 1 }
				}
				res := r5.r5_ntt_discover_2048(&ctx, scr, sig[:])
				if res.found && int(res.period) == p { sc_ok[sc] += 1 }
				else if res.found { sc_fp[sc] += 1 }

			case 3: // two_coprime_long peeling
				cop_pairs := [6][2]int{{71, 103}, {79, 127}, {83, 139}, {89, 151}, {97, 163}, {101, 173}}
				pr := cop_pairs[tr % 6]
				p1, p2 := pr[0], pr[1]
				o1 := int(r5.r5_rng_below(&rng, u32(p1)))
				o2 := int(r5.r5_rng_below(&rng, u32(p2)))
				for t := o1; t < r5.R5_W; t += p1 { sig[t] = 1 }
				for t := o2; t < r5.R5_W; t += p2 { sig[t] = 1 }
				r1 := r5.r5_ntt_discover_2048(&ctx, scr, sig[:])
				if r1.found {
					r5.r5_peel_residual(sig[:], r1.period, r1.offset)
					r2 := r5.r5_ntt_discover_2048(&ctx, scr, sig[:])
					got1, got2 := int(r1.period), int(r2.period)
					if r2.found && ((got1 == p1 && got2 == p2) || (got1 == p2 && got2 == p1)) {
						sc_ok[sc] += 1
					} else if r2.found {
						sc_fp[sc] += 1
					}
				}

			case 4: // short_plus_long_crt (short peeled via symphonia residual)
				ps := 11 + int(r5.r5_rng_below(&rng, 20))
				pl := 71 + int(r5.r5_rng_below(&rng, 160))
				os_ := int(r5.r5_rng_below(&rng, u32(ps)))
				ol := int(r5.r5_rng_below(&rng, u32(pl)))
				for t := os_; t < r5.R5_W; t += ps { sig[t] = 1 }
				for t := ol; t < r5.R5_W; t += pl { sig[t] = 1 }
				r5.r5_peel_residual(sig[:], u16(ps), u16(os_))
				res := r5.r5_ntt_discover_2048(&ctx, scr, sig[:])
				if res.found && int(res.period) == pl { sc_ok[sc] += 1 }
				else if res.found { sc_fp[sc] += 1 }

			case 5: // alias_2g_3g_trap (g in [65..85]: pulses at 2g and 3g only, NEVER admit g!)
				g := 65 + int(r5.r5_rng_below(&rng, 21))
				for t := 0; t < r5.R5_W; t += 2 * g { sig[t] = 1 }
				for t := 0; t < r5.R5_W; t += 3 * g { sig[t] = 1 }
				res := r5.r5_ntt_discover_2048(&ctx, scr, sig[:])
				if !res.found || int(res.period) != g { sc_ok[sc] += 1 }
				else { sc_fp[sc] += 1 }

			case 6: // pure_poisson_1_32
				for t in 0 ..< r5.R5_W { if r5.r5_rng_below(&rng, 32) == 0 { sig[t] = 1 } }
				res := r5.r5_ntt_discover_2048(&ctx, scr, sig[:])
				if !res.found { sc_ok[sc] += 1 } else { sc_fp[sc] += 1 }

			case 7: // pure_poisson_1_16
				for t in 0 ..< r5.R5_W { if r5.r5_rng_below(&rng, 16) == 0 { sig[t] = 1 } }
				res := r5.r5_ntt_discover_2048(&ctx, scr, sig[:])
				if !res.found { sc_ok[sc] += 1 } else { sc_fp[sc] += 1 }

			case 8: // too_long_negative_p380
				off := int(r5.r5_rng_below(&rng, 380))
				for t := off; t < r5.R5_W; t += 380 { sig[t] = 1 }
				res := r5.r5_ntt_discover_2048(&ctx, scr, sig[:])
				if !res.found { sc_ok[sc] += 1 } else { sc_fp[sc] += 1 }
			}
		}
		rec := r5.R5_Receipt_64{
			coincidence_period = u64(sc_ok[sc]),
			coincidence_offset = u64(sc_fp[sc]),
			isomer_id          = .ISO_D_EVENT_GATED,
			status             = .OK_LOCKED if sc <= 4 else .REFUSED_NO_RHYTHM,
			aux_digest         = u64(sc),
		}
		append_rec(&recs, &ch, &rec)
	}

	// =========================================================================
	// R5-G2 · TEMPOLOGOS Short x Long CRT Verification (30 pairs + 10 incompat)
	// =========================================================================
	short_primes := [6]u64{7, 11, 13, 23, 37, 61}
	long_primes  := [5]u64{67, 101, 149, 197, 251}
	g2_ticks_ok: u64 = 0
	g2_ticks_mm: u64 = 0
	g2_incompat_ok := 0
	rng_g2 := r5.R5_Rng{0x5200_2026_1224}
	for sp, si in short_primes {
		for lp, li in long_primes {
			sr := u64(r5.r5_rng_below(&rng_g2, u32(sp)))
			lr := u64(r5.r5_rng_below(&rng_g2, u32(lp)))
			prog, _, _, st := r5.r5_compile_crt(sp, sr, lp, lr)
			if st != .OK_LOCKED { g2_ticks_mm += 4096; continue }
			for tick in u64(0) ..< 4096 {
				got := sym.tl_tick(&prog)
				want := (tick % sp == sr) && (tick % lp == lr)
				if got == want { g2_ticks_ok += 1 } else { g2_ticks_mm += 1 }
			}
			_ = si; _ = li
		}
	}
	incompat_pairs := [10][4]u64{
		{6, 0, 66, 1}, {10, 2, 70, 5}, {12, 1, 84, 3}, {14, 0, 98, 2}, {15, 4, 105, 5},
		{18, 2, 126, 5}, {20, 3, 140, 4}, {21, 1, 147, 4}, {24, 0, 168, 7}, {30, 5, 210, 6},
	}
	for ip in incompat_pairs {
		_, _, _, st := r5.r5_compile_crt(ip[0], ip[1], ip[2], ip[3])
		if st == .REFUSED_INCOMPATIBLE { g2_incompat_ok += 1 }
	}
	rec_g2 := r5.R5_Receipt_64{
		coincidence_period = g2_ticks_ok,
		coincidence_offset = g2_ticks_mm,
		isomer_id          = .ISO_D_EVENT_GATED,
		status             = .OK_LOCKED if (g2_ticks_mm == 0 && g2_incompat_ok == 10) else .REFUSED_CONTRACT,
		flags              = r5.R5_FLAG_CRT_COMPILED,
		aux_digest         = u64(g2_incompat_ok),
	}
	append_rec(&recs, &ch, &rec_g2)

	// =========================================================================
	// R5-G3 · 8,192-Tick Streaming Lifecycle with t=4096 Shift (20 streams)
	// =========================================================================
	STREAMS :: 20
	TICKS :: 8192
	isomers := [4]r5.R5_Isomer{.SYMPHONIA_64_ONLY, .ISO_A_NTT_POLL, .ISO_B_NTT_ONCE, .ISO_D_EVENT_GATED}
	iso_names := [4]string{"SYMPHONIA_64_ONLY", "ISO_A_NTT_POLL", "ISO_B_NTT_ONCE", "ISO_D_EVENT_GATED"}
	g3_tp: [4]u64
	g3_fp: [4]u64
	g3_fn: [4]u64
	g3_ntt: [4]u64

	for s_idx in 0 ..< STREAMS {
		rng := r5.R5_Rng{0x5300_0000 + u64(s_idx) * 0x9e37_79b9_7f4a_7c15}
		ps := 11 + int(r5.r5_rng_below(&rng, 19)) // [11..29]
		os_ := int(r5.r5_rng_below(&rng, u32(ps)))
		pl1 := 71 + int(r5.r5_rng_below(&rng, 100)) // [71..170]
		ol1 := int(r5.r5_rng_below(&rng, u32(pl1)))
		pl2 := 97 + int(r5.r5_rng_below(&rng, 120)) // [97..216]
		if pl2 == pl1 { pl2 += 13 }
		ol2 := int(r5.r5_rng_below(&rng, u32(pl2)))

		for ai in 0 ..< 4 { r5.r5_stream_init(&st_pool[ai], isomers[ai]) }

		for t in 0 ..< TICKS {
			pl := pl2 if t >= 4096 else pl1
			ol := ol2 if t >= 4096 else ol1
			true_short := (t % ps) == os_
			true_long  := (t % pl) == ol
			pulse := true_short || true_long
			if true_long && !true_short && r5.r5_rng_below(&rng, 10) == 0 {
				pulse = false // 10% dropout
			}
			if !pulse && r5.r5_rng_below(&rng, 256) == 0 {
				pulse = true // 1/256 noise
			}
			settled := (t >= 2200 && t <= 4095) || (t >= 6200 && t <= 8191)
			for ai in 0 ..< 4 {
				pred_l, _ := r5.r5_stream_step(&st_pool[ai], &ctx, pulse)
				if settled {
					if pred_l && true_long { g3_tp[ai] += 1 }
					else if pred_l && !true_long { g3_fp[ai] += 1 }
					else if !pred_l && true_long { g3_fn[ai] += 1 }
				}
			}
		}
		for ai in 0 ..< 4 { g3_ntt[ai] += u64(st_pool[ai].ntt_calls) }
		rec_s := r5.R5_Receipt_64{
			isomer_id   = .ISO_D_EVENT_GATED,
			status      = .OK_RESYNCED if st_pool[3].shift_events > 0 else .OK_LOCKED,
			flags       = r5.R5_FLAG_LONG_LOCKED | (r5.R5_FLAG_SHIFT_DETECTED if st_pool[3].shift_events > 0 else 0),
			long_period = st_pool[3].long_period,
			long_offset = st_pool[3].long_offset,
			ntt_calls   = st_pool[3].ntt_calls,
			f1_permille = r5.r5_f1_permille(g3_tp[3], g3_fp[3], g3_fn[3]),
		}
		append_rec(&recs, &ch, &rec_s)
	}

	// =========================================================================
	// R5-G4 · Mandatory Red-Marker Control: +/-1 Tick Arrival Jitter (30 trials)
	// =========================================================================
	jit_recovered := 0
	jit_refused := 0
	for tr in 0 ..< 30 {
		rng := r5.R5_Rng{0x5400_0000 + u64(tr) * 0x1010_0101}
		p := 89 + int(r5.r5_rng_below(&rng, 140))
		off := int(r5.r5_rng_below(&rng, u32(p)))
		for i in 0 ..< r5.R5_W { sig[i] = 0 }
		for t := off; t < r5.R5_W; t += p {
			j := int(r5.r5_rng_below(&rng, 3)) - 1 // {-1, 0, +1}
			at := t + j
			if at >= 0 && at < r5.R5_W { sig[at] = 1 }
		}
		res := r5.r5_ntt_discover_2048(&ctx, scr, sig[:])
		if res.found && int(res.period) == p { jit_recovered += 1 }
		else if !res.found { jit_refused += 1 }
	}
	rec_g4 := r5.R5_Receipt_64{
		coincidence_period = u64(jit_recovered),
		coincidence_offset = u64(jit_refused),
		isomer_id          = .ISO_D_EVENT_GATED,
		status             = .REFUSED_NO_RHYTHM,
		flags              = r5.R5_FLAG_JITTER_REFUSED,
	}
	append_rec(&recs, &ch, &rec_g4)

	// =========================================================================
	// R5-G6 · Native p50/p95 latencies (outside receipt chain!)
	// =========================================================================
	TN :: 128
	t_disc: [TN]i64
	t_tick: [TN]i64
	t_tl:   [TN]i64
	for i in 0 ..< r5.R5_W { sig[i] = 1 if (i % 137) == 29 else 0 }
	r5.r5_stream_init(&st_pool[3], .ISO_D_EVENT_GATED)
	st_pool[3].long_locked = true; st_pool[3].long_period = 137; st_pool[3].long_down = 50; st_pool[3].long_conf = 8
	prog_b, _, _, _ := r5.r5_compile_crt(13, 5, 137, 29)

	for i in 0 ..< TN {
		sw := time.tick_now()
		_ = r5.r5_ntt_discover_2048(&ctx, scr, sig[:])
		t_disc[i] = time.duration_nanoseconds(time.tick_since(sw))

		sw = time.tick_now()
		for _ in 0 ..< 1000 { _, _ = r5.r5_stream_step(&st_pool[3], &ctx, false) }
		t_tick[i] = time.duration_nanoseconds(time.tick_since(sw)) / 1000

		sw = time.tick_now()
		for _ in 0 ..< 1000 { _ = sym.tl_tick(&prog_b) }
		t_tl[i] = time.duration_nanoseconds(time.tick_since(sw)) / 1000
	}
	slice.sort(t_disc[:]); slice.sort(t_tick[:]); slice.sort(t_tl[:])

	// Write binary receipt chain + JSON summary
	bin_path := strings.concatenate({out_dir, "\\r5_receipts.bin"}, context.temp_allocator)
	_ = os.write_entire_file(bin_path, recs[:])

	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, "{{\n")
	fmt.sbprintf(&b, "  \"attempt\": \"r5-a001\",\n")
	fmt.sbprintf(&b, "  \"receipt_count\": %d,\n", ch.tick)
	fmt.sbprintf(&b, "  \"chain_root\": \"0x%016x\",\n", ch.root)
	fmt.sbprintf(&b, "  \"receipts_bin_bytes\": %d,\n", len(recs))
	fmt.sbprintf(&b, "  \"structs\": {{\n")
	fmt.sbprintf(&b, "    \"R5_Receipt_64\": %d,\n", size_of(r5.R5_Receipt_64))
	fmt.sbprintf(&b, "    \"R5_Stream_State\": %d,\n", size_of(r5.R5_Stream_State))
	fmt.sbprintf(&b, "    \"Ntt_Ctx_Struct\": %d,\n", size_of(ntt.Ctx))
	fmt.sbprintf(&b, "    \"Ntt_Scratch_Bytes\": %d\n", len(ctx.scratch) * size_of(u64))
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g1_discovery\": {{\n")
	for sc in 0 ..< 9 {
		comma := "," if sc < 8 else ""
		fmt.sbprintf(&b, "    \"%s\": {{\"ok\": %d, \"fp\": %d}}%s\n", sc_names[sc], sc_ok[sc], sc_fp[sc], comma)
	}
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g2_crt\": {{\n")
	fmt.sbprintf(&b, "    \"ticks_ok\": %d, \"ticks_mismatch\": %d, \"incompat_refused\": %d\n", g2_ticks_ok, g2_ticks_mm, g2_incompat_ok)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g3_streaming\": {{\n")
	for ai in 0 ..< 4 {
		comma := "," if ai < 3 else ""
		f1 := r5.r5_f1_permille(g3_tp[ai], g3_fp[ai], g3_fn[ai])
		fmt.sbprintf(&b, "    \"%s\": {{\"tp\": %d, \"fp\": %d, \"fn\": %d, \"f1_pm\": %d, \"ntt_total\": %d}}%s\n",
			iso_names[ai], g3_tp[ai], g3_fp[ai], g3_fn[ai], f1, g3_ntt[ai], comma)
	}
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g4_jitter\": {{\n")
	fmt.sbprintf(&b, "    \"recovered\": %d, \"refused\": %d\n", jit_recovered, jit_refused)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"timings_ns\": {{\n")
	fmt.sbprintf(&b, "    \"r5_ntt_discover_2048_p50_ns\": %d, \"r5_ntt_discover_2048_p95_ns\": %d,\n", pct_ns(t_disc[:], 50), pct_ns(t_disc[:], 95))
	fmt.sbprintf(&b, "    \"iso_d_locked_tick_p50_ns\": %d, \"iso_d_locked_tick_p95_ns\": %d,\n", pct_ns(t_tick[:], 50), pct_ns(t_tick[:], 95))
	fmt.sbprintf(&b, "    \"tl_tick_p50_ns\": %d, \"tl_tick_p95_ns\": %d\n", pct_ns(t_tl[:], 50), pct_ns(t_tl[:], 95))
	fmt.sbprintf(&b, "  }}\n")
	fmt.sbprintf(&b, "}}\n")

	sum_path := strings.concatenate({out_dir, "\\R5-SUMMARY.json"}, context.temp_allocator)
	_ = os.write_entire_file(sum_path, transmute([]u8)strings.to_string(b))

	fmt.printf("R5_RUN_OK receipts=%d bytes=%d root=0x%016x\n", ch.tick, len(recs), ch.root)
	for sc in 0 ..< 9 { fmt.printf("G1 %s: ok=%d/30 fp=%d\n", sc_names[sc], sc_ok[sc], sc_fp[sc]) }
	fmt.printf("G2 CRT: ok=%d mm=%d incompat=%d/10\n", g2_ticks_ok, g2_ticks_mm, g2_incompat_ok)
	for ai in 0 ..< 4 {
		fmt.printf("G3 %s: f1=%d tp=%d fp=%d fn=%d ntt_tot=%d\n",
			iso_names[ai], r5.r5_f1_permille(g3_tp[ai], g3_fp[ai], g3_fn[ai]), g3_tp[ai], g3_fp[ai], g3_fn[ai], g3_ntt[ai])
	}
	fmt.printf("G4 JITTER: rec=%d/30 ref=%d/30\n", jit_recovered, jit_refused)
}
