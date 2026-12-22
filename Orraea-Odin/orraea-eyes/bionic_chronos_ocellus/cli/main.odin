package main

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import cr "../src"
import abi "../../ocellus_abi_v2"

@(private)
cli_rng :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	s^ = x
	return x * 0x2545_f491_4f6c_dd1d
}

write_functional_receipt :: proc(out_path: string) -> bool {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	// G1: HDR scaling 1x..10,000x + stasis
	scales := [5]u32{1, 10, 100, 1000, 10000}
	seq := [12]u32{100, 105, 140, 140, 100, 60, 60, 120, 200, 200, 150, 150}
	ref_p: [12]i8
	hdr_matches := 0
	for si in 0 ..< 5 {
		st: cr.DVS_Pixel_State
		cr.dvs_pixel_init(&st, seq[0] * scales[si], 51)
		ok := true
		for ti in 0 ..< 12 {
			ev, _ := cr.dvs_step(&st, seq[ti] * scales[si], u32(ti), 0)
			if si == 0 { ref_p[ti] = ev.polarity } else if ev.polarity != ref_p[ti] { ok = false }
		}
		if ok { hdr_matches += 1 }
	}
	stasis: cr.DVS_Pixel_State
	cr.dvs_pixel_init(&stasis, 500, 32)
	stasis_sp := 0
	for ti in 0 ..< 10000 {
		_, em := cr.dvs_step(&stasis, 500, u32(ti), 0)
		if em { stasis_sp += 1 }
	}

	// G2: Coherent edge tau_true_q8 = 512 (2.0 ticks/ch)
	jb: cr.Jeffress_Bank
	cr.jeffress_reset(&jb)
	for ch in 0 ..< cr.JEFFRESS_CHANNELS {
		ev := cr.Chronos_Event_16{timestamp = u32(10 + ch * 2), channel_x = u16(ch), polarity = 1}
		cr.jeffress_ingest(&jb, &ev)
	}
	jm := cr.jeffress_readout(&jb, 8, 2500)

	// G3: Micro-saccade static + exo
	sc0: [cr.RETINA_PIXELS]u32
	for y in 0 ..< cr.RETINA_H {
		for x in 0 ..< cr.RETINA_W { sc0[y * cr.RETINA_W + x] = 100 if x < 4 else 500 }
	}
	ms_stat := cr.run_microsaccade_cycle(&sc0, &sc0, &sc0, 32)
	sc2 := sc0
	sc2[3 * cr.RETINA_W + 6] = 2000
	ms_exo := cr.run_microsaccade_cycle(&sc0, &sc0, &sc2, 32)

	// G4: Looming TTC exact (r1=20, r2=25, dt=10 => TTC = 20*10/5 = 40!)
	b1 := cr.Quad_Box{t = 10, left = -20, right = 20, top = -20, bottom = 20}
	b2 := cr.Quad_Box{t = 20, left = -25, right = 25, top = -25, bottom = 25}
	lm := cr.looming_eval_boxes(b1, b2)
	ch := cr.run_cold_h_calibration("C:/orraea-odin-target/orraea-eyes/bionic-chronos-ocellus/a001/cold-h-calib")

	// G5: CBWA + ABI v2 (.Bionic_Chronos = 7)
	cg := cr.evaluate_cbwa_chronos_gate()
	causal := abi.Causal_Stamp{source_epoch = 7, available_epoch = 7, origin_root = 0xBC}
	action := abi.Probe_Action{probe_cost = 4, is_perturbing = false, consult_region_r = 0x03}
	rc, rc_ok := cr.emit_chronos_receipt(1, 2, &lm, causal, action)

	fmt.sbprintf(&b, "{{\n")
	fmt.sbprintf(&b, "  \"schema\": \"BIONIC-CHRONOS-OCELLUS-A001-FUNCTIONAL-RECEIPT-V01\",\n")
	fmt.sbprintf(&b, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	fmt.sbprintf(&b, "  \"attempt\": \"bionic-chronos-ocellus-a001\",\n")
	fmt.sbprintf(&b, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"sizes\": {{\"event_16\": %d, \"motion_32\": %d, \"ocellus_receipt_64\": %d}},\n",
		size_of(cr.Chronos_Event_16), size_of(cr.Chronos_Motion_32), size_of(abi.Ocellus_Receipt))
	fmt.sbprintf(&b, "  \"g1_dvs_ttfs\": {{\"hdr_scale_matches\": %d, \"stasis_spikes\": %d, \"stasis_skips\": %d}},\n",
		hdr_matches, stasis_sp, stasis.stasis_skips)
	fmt.sbprintf(&b, "  \"g2_jeffress\": {{\"tau_q8\": %d, \"peak_votes\": %d, \"total_votes\": %d, \"belnap\": %d, \"motion_kind\": %d}},\n",
		jm.tau_q8, jm.peak_votes, jm.total_votes, jm.belnap, jm.motion_kind)
	fmt.sbprintf(&b, "  \"g3_microsaccade\": {{\"troxler_spikes\": %d, \"static_edges\": %d, \"static_exo\": %d, \"exo_detected\": %d}},\n",
		ms_stat.troxler_spikes, ms_stat.static_edge_cnt, ms_stat.exo_residual_cnt, ms_exo.exo_residual_cnt)
	fmt.sbprintf(&b, "  \"g4_looming_cold_h\": {{\"ttc_ticks\": %d, \"motion_kind\": %d, \"cold_opened\": %v, \"reopen_payload_bytes\": %d, \"chunks_total\": %d, \"chunks_read\": %d, \"chunks_skipped\": %d, \"exact_match\": %v, \"lossy_refused\": %v, \"tamper_refused\": %v}},\n",
		lm.ttc_ticks, lm.motion_kind, ch.opened, ch.reopen_payload_bytes, ch.chunks_total, ch.chunks_read, ch.chunks_skipped, ch.exact_match, ch.lossy_refused, ch.tamper_refused)
	fmt.sbprintf(&b, "  \"g5_governance\": {{\"contingent_sandbox_allowed\": %v, \"contingent_commit_blocked\": %v, \"proven_commit_allowed\": %v, \"secret_blocked\": %v, \"exceeded_blocked\": %v, \"abi_v2_ok\": %v, \"ocellus_kind\": %d, \"belnap\": \"%v\"}}\n",
		cg.contingent_sandbox_allowed, cg.contingent_commit_blocked, cg.proven_commit_allowed, cg.secret_blocked, cg.exceeded_blocked, rc_ok, u8(rc.ocellus), rc.belnap)
	fmt.sbprintf(&b, "}}\n")
	return os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)) == nil
}

run_bench :: proc(mode: string, iters: int) -> bool {
	samples := make([]f64, iters)
	defer delete(samples)
	st: cr.DVS_Pixel_State
	cr.dvs_pixel_init(&st, 200, 32)
	sc0: [cr.RETINA_PIXELS]u32
	for i in 0 ..< cr.RETINA_PIXELS { sc0[i] = 100 if (i & 1) == 0 else 500 }
	b1 := cr.Quad_Box{t = 10, left = -20, right = 20, top = -20, bottom = 20}
	b2 := cr.Quad_Box{t = 20, left = -25, right = 25, top = -25, bottom = 25}
	sink: u64 = 0
	ops := 1
	s: u64 = 0x1234_5678_9ABC_DEF0
	for i in 0 ..< iters {
		t0 := time.now()
		switch mode {
		case "DVS_STEP":
			ops = 1000
			for j in 0 ..< 1000 {
				ev, _ := cr.dvs_step(&st, u32(200 + (j & 1) * 100), u32(j), 0)
				sink ~= u64(ev.polarity)
			}
		case "JEFFRESS_16CH":
			ops = 100
			for _ in 0 ..< 100 {
				jb: cr.Jeffress_Bank
				cr.jeffress_reset(&jb)
				for ch in 0 ..< 16 {
					ev := cr.Chronos_Event_16{timestamp = u32(10 + ch * 2), channel_x = u16(ch), polarity = 1}
					cr.jeffress_ingest(&jb, &ev)
				}
				sink ~= u64(cr.jeffress_readout(&jb).tau_q8)
			}
		case "MICROSACCADE_8X8":
			ops = 50
			for _ in 0 ..< 50 {
				r := cr.run_microsaccade_cycle(&sc0, &sc0, &sc0, 32)
				sink ~= u64(r.static_edge_cnt)
			}
		case "LOOMING_TTC":
			ops = 1000
			for _ in 0 ..< 1000 {
				m := cr.looming_eval_boxes(b1, b2)
				sink ~= u64(m.ttc_ticks) ~ (cli_rng(&s) & 1)
			}
		case:
			return false
		}
		samples[i] = time.duration_seconds(time.diff(t0, time.now())) * 1e6 / f64(ops)
	}
	slice.sort(samples)
	fmt.printf("{{\"mode\":\"%s\",\"iters\":%d,\"ops_per_iter\":%d,\"p50_us\":%.4f,\"p95_us\":%.4f,\"p99_us\":%.4f,\"sink\":%d}}\n",
		mode, iters, ops, samples[iters / 2], samples[(iters * 95) / 100], samples[(iters * 99) / 100], sink)
	return true
}

main :: proc() {
	if len(os.args) < 3 {
		fmt.eprintln("usage: bionic_chronos_ocellus --functional <out.json> | --bench <mode> <iters>")
		os.exit(2)
	}
	if os.args[1] == "--functional" {
		if !write_functional_receipt(os.args[2]) { os.exit(1) }
		return
	}
	if os.args[1] == "--bench" && len(os.args) >= 4 {
		iters, ok := strconv.parse_int(os.args[3])
		if !ok || iters <= 0 || !run_bench(os.args[2], iters) { os.exit(2) }
		return
	}
	os.exit(2)
}
