package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import ms "../src"

wave_name :: proc(id: u8) -> string {
	switch id {
	case 0: return "W_IMPULSE_1"
	case 1: return "W_PULSE_Q4"
	case 2: return "W_PULSE_Q8"
	case 3: return "W_PULSE_Q2"
	case 4: return "W_DIRICHLET_252"
	case 5: return "W_RAMP_TRI"
	case 6: return "W_PRECHARGE_BURST"
	case 7: return "W_DIRICHLET_192"
	case 8: return "W_PULSE_252_D4"
	case 9: return "W_PULSE_252_D8"
	case 10: return "W_BURST_126_D2"
	}
	return "UNKNOWN"
}

clad_name :: proc(id: u8) -> string {
	switch id {
	case 0: return "CLAD_NONE_K104"
	case 1: return "CLAD_LOW_K2"
	case 2: return "CLAD_BULK_K16"
	case 3: return "LIVING_PHYSIS"
	}
	return "UNKNOWN"
}

mode_name :: proc(m: ms.Plastic_Mode) -> string {
	switch m {
	case .FROZEN: return "FROZEN"
	case .PHYSIS: return "PHYSIS"
	case .TERO:   return "TERO"
	case .HYBRID: return "HYBRID"
	}
	return "UNKNOWN"
}

regime_name :: proc(r: ms.S1_Regime) -> string {
	switch r {
	case .DEADZONE: return "DEADZONE"
	case .STEALTH:  return "STEALTH"
	case .CARVING:  return "CARVING"
	}
	return "UNKNOWN"
}

main :: proc() {
	out_path := "C:/orraea-odin-target/mycelium-signal-a001/mycelium_signal_a001_results.json"
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--out=") { out_path = arg[len("--out="):] }
	}
	t0 := time.now()
	rep := new(ms.Msig_Report); defer free(rep)
	rep^ = ms.run_mycelium_signal_a001()
	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))

	fmt.printf("==========================================================================\n")
	fmt.printf("MYCELIUM-SIGNAL-A001 · Channel Characterization & Propagation Study\n")
	fmt.printf("==========================================================================\n")
	fmt.printf("ops=%d | max_ledger_err=%d | neg_clamps=%d | elapsed=%d ms | root=0x%016x\n",
		rep.ops, rep.max_lerr, rep.neg_clamps, elapsed_ms, rep.root)

	// Print S1 highlights (Living PHYSIS at d=8, s_u=7 and d=16, s_u=7)
	fmt.printf("\n[S1 · PHASE DIAGRAM HIGHLIGHTS (E_in=4096, Living PHYSIS, d=8)]\n")
	for i := 0; i < rep.n_s1; i += 1 {
		r := rep.s1[i]
		if r.sub == 2 && r.d == 8 && (r.s_u == 5 || r.s_u == 7) {
			fmt.printf("  s_u=%d A=%4d | e_rx=%4d e_flr=%4d d_meas=%4d pk=%3d t_arr=%3d | %s\n",
				r.s_u, r.amp, r.e_rx, r.e_floor, r.d_meas, r.peak_rx, r.t_arr, regime_name(r.regime))
		}
	}

	// Print S2 full table
	fmt.printf("\n[S2 · WAVEFORM & CREST-FACTOR SHOOTOUT (d=7)]\n")
	for i := 0; i < rep.n_s2; i += 1 {
		r := rep.s2[i]
		tag := "CAP252" if r.cap_252 else ("LIV   " if r.is_living else "CARV  ")
		fmt.printf("  %s s_u=%d %-17s | E=%4d rx=%4d flr=%4d scar=%3d pk_u=%4d pk_rx=%3d arr=%2d fwhm=%2d\n",
			tag, r.s_u, wave_name(r.name_id), r.e_in, r.e_rx, r.e_floor, r.d_meas, r.peak_u, r.peak_rx, r.t_arr, r.fwhm)
	}

	// Print S3 full table
	fmt.printf("\n[S3 · 2D BEAM WIDTH & CLADDING (16x16, d=6, cap=512, E_in=2048)]\n")
	for i := 0; i < rep.n_s3; i += 1 {
		r := rep.s3[i]
		fmt.printf("  %-14s w=%d | rx=%4d out=%4d flr=%4d lin=%4d scar=%4d dK=%+5d pk=%3d arr=%3d\n",
			clad_name(r.clad_mode), r.width, r.e_rx, r.e_outside, r.e_floor, r.e_lin, r.d_meas, r.sum_kh_d, r.peak_rx, r.t_arr)
	}

	// Print S4 relay table
	fmt.printf("\n[S4 · RELAY TUNING & CARRIER CADENCE (1D d=31, E_total = E_tx + E_relay)]\n")
	for i := 0; i < rep.n_s4; i += 1 {
		r := rep.s4[i]
		st := "WARM" if r.warm else "COLD"
		fmt.printf("  %s r=%d thr=%d cl=%2d cad=%2d | ok=%v rst=%v arr=%3d fires=%3d E_tx=%4d E_rel=%5d E_tot=%5d\n",
			st, r.spacing, r.theta_r, r.cool_r, r.cadence, r.reached, r.rest_ok, r.t_arr, r.fires, r.e_tx_in, r.e_relay_in, r.e_total_in)
	}

	// Print S5a highlights (BER==0 shortest T_bit per s_u)
	fmt.printf("\n[S5a · PRBS-15 BITRATE / EYE OPENING (d=7, E_per_bit=128)]\n")
	for i := 0; i < rep.n_s5a; i += 1 {
		r := rep.s5a[i]
		if !r.act_reset && (r.t_bit == 16 || r.t_bit == 32 || r.t_bit == 48 || r.t_bit == 64) {
			fmt.printf("  PASS s_u=%d T=%2d | ber=%d/15 min1=%3d max0=%3d eye=%+4d\n",
				r.s_u, r.t_bit, r.best_ber, r.min_one, r.max_zero, r.eye_open)
		}
		if r.act_reset && (r.t_bit == 12 || r.t_bit == 16 || r.t_bit == 24) {
			fmt.printf("  RST  s_u=%d T=%2d | ber=%d/15 min1=%3d max0=%3d eye=%+4d\n",
				r.s_u, r.t_bit, r.best_ber, r.min_one, r.max_zero, r.eye_open)
		}
	}

	// Print S5b crosstalk
	fmt.printf("\n[S5b · PARALLEL-LANE CROSSTALK (12x12, d=6, cap=512, E_in=2048)]\n")
	for i := 0; i < rep.n_s5b; i += 1 {
		r := rep.s5b[i]
		fmt.printf("  k_bulk=%2d sep=%d | rx_A=%4d rx_B=%4d | pk_A=%3d pk_B=%3d\n",
			r.k_bulk, r.sep, r.e_rx_a, r.e_rx_b, r.peak_a, r.peak_b)
	}

	// Print S5c law shootout
	fmt.printf("\n[S5c · PHYSIS vs TERO vs HYBRID (12x12, silent rest wave_sum==0)]\n")
	for i := 0; i < rep.n_s5c; i += 1 {
		r := rep.s5c[i]
		fmt.printf("  k_min=%2d %-6s | carve_ok=%v rest=%v | warm_E=%4d fwd=%4d side=%4d pk=%3d/%3d dK=%+5d w_scar=%4d\n",
			r.k_min, mode_name(r.mode), r.carve_ok, r.rest_ok, r.warm_e_in, r.warm_e_fwd, r.warm_e_side, r.warm_peak_f, r.warm_peak_s, r.warm_dk, r.d_meas_warm)
	}

	// Serialize full JSON for Python oracle & downstream analysis
	sb: strings.Builder
	strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"campaign\": \"physis-mycelium-v01\",\n  \"attempt\": \"mycelium-signal-a001\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"elapsed_ms\": %d,\n  \"ops\": %d,\n  \"max_ledger_err\": %d,\n  \"neg_clamps\": %d,\n  \"origin_root\": \"0x%016x\",\n",
		elapsed_ms, rep.ops, rep.max_lerr, rep.neg_clamps, rep.root)

	strings.write_string(&sb, "  \"s1\": [\n")
	for i := 0; i < rep.n_s1; i += 1 {
		r := rep.s1[i]
		fmt.sbprintf(&sb, "    {{\"sub\":%d,\"d\":%d,\"s_u\":%d,\"amp\":%d,\"e_in\":%d,\"e_rx\":%d,\"e_flr\":%d,\"e_lin\":%d,\"e_res\":%d,\"e_lk\":%d,\"d_meas\":%d,\"pk\":%d,\"t_arr\":%d,\"reg\":\"%s\",\"lerr\":%d}}%s\n",
			r.sub, r.d, r.s_u, r.amp, r.e_in, r.e_rx, r.e_floor, r.e_lin, r.e_resid, r.e_cold_lk, r.d_meas, r.peak_rx, r.t_arr, regime_name(r.regime), r.ledger_err, "," if i < rep.n_s1 - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"s2\": [\n")
	for i := 0; i < rep.n_s2; i += 1 {
		r := rep.s2[i]
		fmt.sbprintf(&sb, "    {{\"name\":\"%s\",\"liv\":%v,\"cap252\":%v,\"s_u\":%d,\"e_in\":%d,\"e_rx\":%d,\"e_flr\":%d,\"e_lin\":%d,\"e_res\":%d,\"d_meas\":%d,\"pk_u\":%d,\"pk_rx\":%d,\"t_arr\":%d,\"t_pk\":%d,\"fwhm\":%d,\"lerr\":%d}}%s\n",
			wave_name(r.name_id), r.is_living, r.cap_252, r.s_u, r.e_in, r.e_rx, r.e_floor, r.e_lin, r.e_resid, r.d_meas, r.peak_u, r.peak_rx, r.t_arr, r.t_peak, r.fwhm, r.ledger_err, "," if i < rep.n_s2 - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"s3\": [\n")
	for i := 0; i < rep.n_s3; i += 1 {
		r := rep.s3[i]
		fmt.sbprintf(&sb, "    {{\"clad\":\"%s\",\"w\":%d,\"e_in\":%d,\"e_rx\":%d,\"e_out\":%d,\"e_flr\":%d,\"e_lin\":%d,\"e_res\":%d,\"d_meas\":%d,\"dK\":%d,\"pk\":%d,\"t_arr\":%d,\"lerr\":%d}}%s\n",
			clad_name(r.clad_mode), r.width, r.e_in, r.e_rx, r.e_outside, r.e_floor, r.e_lin, r.e_resid, r.d_meas, r.sum_kh_d, r.peak_rx, r.t_arr, r.ledger_err, "," if i < rep.n_s3 - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"s4\": [\n")
	for i := 0; i < rep.n_s4; i += 1 {
		r := rep.s4[i]
		fmt.sbprintf(&sb, "    {{\"r\":%d,\"thr\":%d,\"cool\":%d,\"cad\":%d,\"warm\":%v,\"rst\":%v,\"ok\":%v,\"arr\":%d,\"fires\":%d,\"e_tx\":%d,\"e_rel\":%d,\"e_tot\":%d,\"e_rx\":%d,\"e_flr\":%d,\"lerr\":%d}}%s\n",
			r.spacing, r.theta_r, r.cool_r, r.cadence, r.warm, r.rest_ok, r.reached, r.t_arr, r.fires, r.e_tx_in, r.e_relay_in, r.e_total_in, r.e_rx, r.e_floor, r.ledger_err, "," if i < rep.n_s4 - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"s5a\": [\n")
	for i := 0; i < rep.n_s5a; i += 1 {
		r := rep.s5a[i]
		fmt.sbprintf(&sb, "    {{\"s_u\":%d,\"t_bit\":%d,\"rst\":%v,\"ber\":%d,\"thr\":%d,\"min1\":%d,\"max0\":%d,\"eye\":%d,\"epb\":%d}}%s\n",
			r.s_u, r.t_bit, r.act_reset, r.best_ber, r.best_thr, r.min_one, r.max_zero, r.eye_open, r.e_per_bit, "," if i < rep.n_s5a - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"s5b\": [\n")
	for i := 0; i < rep.n_s5b; i += 1 {
		r := rep.s5b[i]
		fmt.sbprintf(&sb, "    {{\"k_bulk\":%d,\"sep\":%d,\"e_in\":%d,\"rx_a\":%d,\"rx_b\":%d,\"pk_a\":%d,\"pk_b\":%d,\"lerr\":%d}}%s\n",
			r.k_bulk, r.sep, r.e_in, r.e_rx_a, r.e_rx_b, r.peak_a, r.peak_b, r.ledger_err, "," if i < rep.n_s5b - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"s5c\": [\n")
	for i := 0; i < rep.n_s5c; i += 1 {
		r := rep.s5c[i]
		fmt.sbprintf(&sb, "    {{\"mode\":\"%s\",\"k_min\":%d,\"carve_e\":%d,\"carve_ok\":%v,\"rest_ok\":%v,\"warm_e\":%d,\"fwd\":%d,\"side\":%d,\"pk_f\":%d,\"pk_s\":%d,\"dK\":%d,\"w_scar\":%d,\"lerr\":%d}}%s\n",
			mode_name(r.mode), r.k_min, r.carve_e_in, r.carve_ok, r.rest_ok, r.warm_e_in, r.warm_e_fwd, r.warm_e_side, r.warm_peak_f, r.warm_peak_s, r.warm_dk, r.d_meas_warm, r.ledger_err, "," if i < rep.n_s5c - 1 else "")
	}
	strings.write_string(&sb, "  ]\n}\n")
	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
}
