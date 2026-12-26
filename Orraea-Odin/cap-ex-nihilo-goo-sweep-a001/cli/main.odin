package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import cgs "../src"
import ex  "../../cap-hildi-ex-nihilo-a001/src"

f1_name :: proc(id: u8) -> string {
	n := [6]string{"F0_HORIZ_LANES", "F1_LIVE_COLLISION", "F2_CHECKER_CLAD", "F3_ADDITIVE_POT", "F4_3D_CUBE_UNFOLD", "F5_NOISE_CTRL"}
	return n[id]
}
f2_name :: proc(id: u8) -> string {
	n := [4]string{"G0_1D_CHAIN", "G1_1D_RING", "G2_2D_CLAD_4x4", "G3_3D_POOL_64"}
	return n[id]
}
f3_name :: proc(id: u8) -> string {
	n := [4]string{"W0_IMPULSE", "W1_STEALTH_FLAT", "W2_DUAL_COLLIDE", "W3_NOISE_CTRL"}
	return n[id]
}
b4_name :: proc(id: u8) -> string {
	n := [4]string{"UNCLAD_K104", "SELF_PHYSIS", "RANK1_CAP_CLAD", "EXNIHILO_CAP_CLAD"}
	return n[id]
}
m5_name :: proc(id: u8) -> string {
	n := [3]string{"RAW_GOO_FULL", "CAP_G_GOO_E_RAW", "CAP_G_GOO_E_BOOST"}
	return n[id]
}
s6_name :: proc(id: u8) -> string {
	n := [7]string{"2D_PRE_SLEEP", "2D_SLEEP_NO_CAP", "2D_SLEEP_REHYD", "3D_PRE_SLEEP", "3D_SLEEP_NO_CAP", "3D_SLEEP_REHYD", "3D_PERP_ZBRIDGE"}
	return n[id]
}
p7_name :: proc(id: u8) -> string {
	n := [3]string{"GOO_ONLY", "CAP_STIFF_NOLIFE", "CAP_LIFECYCLE_ON"}
	return n[id]
}

main :: proc() {
	out_path := "C:/orraea-odin-target/cap-ex-nihilo-goo-sweep-a001/cgs_a001_results.json"
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--out=") { out_path = arg[len("--out="):] }
	}
	t0 := time.now()
	rep := new(cgs.Cgs_Report); defer free(rep)
	st  := new(ex.Ex_Canonical_State); defer free(st)
	ws  := new(ex.Ex_Workspace); defer free(ws)
	cgs.run_cap_goo_sweep(rep, st, ws)
	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))

	fmt.printf("==========================================================================\n")
	fmt.printf("CAP-EX-NIHILO-GOO-SWEEP-A001 · Complete CAP Ex-Nihilo x GOO/PHYSIS Matrix\n")
	fmt.printf("==========================================================================\n")
	fmt.printf("ops=%d | max_lerr=%d | neg_clamps=%d | elapsed=%d ms | root=0x%016x\n",
		rep.ops, rep.max_lerr, rep.neg_clamps, elapsed_ms, rep.root)

	fmt.printf("\n[I1 · GOO -> CAP: SPATIAL PERMEABILITY FABRICS (75%% obs / 25%% blind holdout)]\n")
	for r in rep.i1 {
		fmt.printf("  %-18s | raw=%4d | ExN=%4d (b=%d g=%v B=%3d d=%d) | R1=%4d (b=%d B=%3d)\n",
			f1_name(r.fabric_id), r.ex_fit.raw_unseen_abs,
			r.ex_fit.unseen_abs, r.ex_fit.births, r.ex_fit.births_g, r.ex_fit.logical_bytes, r.ex_fit.conserve_drift,
			r.r1_fit.unseen_abs, r.r1_fit.births, r.r1_fit.logical_bytes)
	}

	fmt.printf("\n[I2 · GOO -> CAP: GREEN'S FUNCTION / TRANSFER MATRIX (75%% obs / 25%% blind holdout)]\n")
	for r in rep.i2 {
		fmt.printf("  %-15s | raw=%4d | ExN=%4d (b=%d g=%v B=%3d) | R1=%4d (b=%d B=%3d)\n",
			f2_name(r.topo_id), r.ex_fit.raw_unseen_abs,
			r.ex_fit.unseen_abs, r.ex_fit.births, r.ex_fit.births_g, r.ex_fit.logical_bytes,
			r.r1_fit.unseen_abs, r.r1_fit.births, r.r1_fit.logical_bytes)
	}

	fmt.printf("\n[I3 · GOO -> CAP: SPATIOTEMPORAL WAVE TOMOGRAPHY u(x,t) (75%% obs / 25%% blind holdout)]\n")
	for r in rep.i3 {
		fmt.printf("  %-15s | raw=%4d | ExN=%4d (b=%d g=%v B=%3d) | R1=%4d (b=%d B=%3d)\n",
			f3_name(r.wave_id), r.ex_fit.raw_unseen_abs,
			r.ex_fit.unseen_abs, r.ex_fit.births, r.ex_fit.births_g, r.ex_fit.logical_bytes,
			r.r1_fit.unseen_abs, r.r1_fit.births, r.r1_fit.logical_bytes)
	}

	fmt.printf("\n[I4 · CAP -> GOO: GRAMMAR-GUIDED CLADDING BLUEPRINT (2D 12x12 & 3D 4x4x4, E=2048)]\n")
	for r in rep.i4 {
		fmt.printf("  %dD %-17s | rx=%4d out=%4d xtalk=%3d scar=%4d arr=%3d | cap_b=%d drift=%d\n",
			r.dim, b4_name(r.builder_id), r.e_rx, r.e_out, r.rx_b, r.d_meas, r.t_arr, r.cap_births, r.cap_drifts)
	}

	fmt.printf("\n[I5 · CAP -> GOO: PREDICTIVE-CODING RESIDUAL ROUTING (d=6, G=200 + novel E)]\n")
	for r in rep.i5 {
		fmt.printf("  E_nov=%3d %-17s | tx_goo=%4d rx=%4d flr=%4d scar=%4d det=%v\n",
			r.e_novel, m5_name(r.mode_id), r.e_tx_goo, r.e_rx_goo, r.e_flr_goo, r.d_meas, r.detected)
	}

	fmt.printf("\n[I6 · CAP <-> GOO: SLEEP/WAKE REHYDRATION (2000t famine) & 3D Z-BRIDGE]\n")
	for r in rep.i6 {
		fmt.printf("  %-16s | E_in=%4d rx=%4d pk=%3d arr=%3d | k_end=%3d drift=%d\n",
			s6_name(r.scenario_id), r.e_in, r.e_rx, r.peak_rx, r.t_arr, r.k_mean_end, r.cap_drifts)
	}

	fmt.printf("\n[I7 · ADVERSARIAL REGIME FLIP (H -> V -> H): STIFF CAP vs LIFECYCLE CAP vs GOO]\n")
	for r in rep.i7 {
		fmt.printf("  %-16s | ph0_H=%4d | ph1_V=%4d (stale=%3d) | ph2_H=%4d | rev=%d wake=%d drift=%d\n",
			p7_name(r.policy_id), r.ph0_rx_h, r.ph1_rx_v, r.ph1_stale, r.ph2_rx_h, r.reversals, r.wakes, r.drifts)
	}

	// JSON output
	sb: strings.Builder
	strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"campaign\": \"physis-mycelium-v01\",\n  \"attempt\": \"cap-ex-nihilo-goo-sweep-a001\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"elapsed_ms\": %d,\n  \"ops\": %d,\n  \"max_lerr\": %d,\n  \"neg_clamps\": %d,\n  \"origin_root\": \"0x%016x\",\n",
		elapsed_ms, rep.ops, rep.max_lerr, rep.neg_clamps, rep.root)

	write_fit :: proc(sb: ^strings.Builder, f: cgs.Cap_Fit_Res) {
		fmt.sbprintf(sb, "{{\"unseen_abs\":%d,\"unseen_n\":%d,\"raw_abs\":%d,\"births\":%d,\"g\":[%d,%d,%d,%d,%d,%d],\"active_e\":%d,\"bytes\":%d,\"drift\":%d,\"exact\":%v}}",
			f.unseen_abs, f.unseen_n, f.raw_unseen_abs, f.births,
			f.births_g[0], f.births_g[1], f.births_g[2], f.births_g[3], f.births_g[4], f.births_g[5],
			f.active_e, f.logical_bytes, f.conserve_drift, f.exact_ok)
	}

	strings.write_string(&sb, "  \"i1\": [\n")
	for r, i in rep.i1 {
		fmt.sbprintf(&sb, "    {{\"name\":\"%s\",\"ex\":", f1_name(r.fabric_id))
		write_fit(&sb, r.ex_fit)
		strings.write_string(&sb, ",\"r1\":")
		write_fit(&sb, r.r1_fit)
		fmt.sbprintf(&sb, "}}%s\n", "," if i < len(rep.i1) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"i2\": [\n")
	for r, i in rep.i2 {
		fmt.sbprintf(&sb, "    {{\"name\":\"%s\",\"ex\":", f2_name(r.topo_id))
		write_fit(&sb, r.ex_fit)
		strings.write_string(&sb, ",\"r1\":")
		write_fit(&sb, r.r1_fit)
		fmt.sbprintf(&sb, "}}%s\n", "," if i < len(rep.i2) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"i3\": [\n")
	for r, i in rep.i3 {
		fmt.sbprintf(&sb, "    {{\"name\":\"%s\",\"ex\":", f3_name(r.wave_id))
		write_fit(&sb, r.ex_fit)
		strings.write_string(&sb, ",\"r1\":")
		write_fit(&sb, r.r1_fit)
		fmt.sbprintf(&sb, "}}%s\n", "," if i < len(rep.i3) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"i4\": [\n")
	for r, i in rep.i4 {
		fmt.sbprintf(&sb, "    {{\"dim\":%d,\"builder\":\"%s\",\"e_in\":%d,\"e_rx\":%d,\"e_out\":%d,\"rx_b\":%d,\"d_meas\":%d,\"t_arr\":%d,\"cap_b\":%d,\"drift\":%d,\"lerr\":%d}}%s\n",
			r.dim, b4_name(r.builder_id), r.e_in, r.e_rx, r.e_out, r.rx_b, r.d_meas, r.t_arr, r.cap_births, r.cap_drifts, r.lerr, "," if i < len(rep.i4) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"i5\": [\n")
	for r, i in rep.i5 {
		fmt.sbprintf(&sb, "    {{\"mode\":\"%s\",\"e_nov\":%d,\"tx_goo\":%d,\"rx\":%d,\"flr\":%d,\"scar\":%d,\"det\":%v,\"lerr\":%d}}%s\n",
			m5_name(r.mode_id), r.e_novel, r.e_tx_goo, r.e_rx_goo, r.e_flr_goo, r.d_meas, r.detected, r.lerr, "," if i < len(rep.i5) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"i6\": [\n")
	for r, i in rep.i6 {
		fmt.sbprintf(&sb, "    {{\"name\":\"%s\",\"e_in\":%d,\"e_rx\":%d,\"pk\":%d,\"arr\":%d,\"k_end\":%d,\"rest\":%v,\"drift\":%d,\"lerr\":%d}}%s\n",
			s6_name(r.scenario_id), r.e_in, r.e_rx, r.peak_rx, r.t_arr, r.k_mean_end, r.rest_ok, r.cap_drifts, r.lerr, "," if i < len(rep.i6) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"i7\": [\n")
	for r, i in rep.i7 {
		fmt.sbprintf(&sb, "    {{\"policy\":\"%s\",\"ph0_h\":%d,\"ph1_v\":%d,\"ph1_stale\":%d,\"ph2_h\":%d,\"rev\":%d,\"wake\":%d,\"drift\":%d,\"lerr\":%d}}%s\n",
			p7_name(r.policy_id), r.ph0_rx_h, r.ph1_rx_v, r.ph1_stale, r.ph2_rx_h, r.reversals, r.wakes, r.drifts, r.lerr, "," if i < len(rep.i7) - 1 else "")
	}
	strings.write_string(&sb, "  ]\n}\n")
	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
}
