package main

import "core:fmt"
import "core:math/bits"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import r3 "../src"
import echo "../../../../echomantia/src"
import pr "../../../../prismatic/src"

DEFAULT_OUT_DIR :: "C:\\orraea-odin-target\\pantheon\\runs\\r3-a001"

append_rec :: proc(buf: ^[dynamic]u8, ch: ^r3.R3_Chain, rec: ^r3.R3_Receipt_64) {
	r3.r3_receipt_seal(ch, rec)
	bytes := transmute([64]u8)rec^
	append(buf, ..bytes[:])
}

pct_ns :: proc(s: []i64, pct: int) -> i64 {
	if len(s) == 0 { return 0 }
	idx := (len(s) * pct) / 100
	if idx >= len(s) { idx = len(s) - 1 }
	return s[idx]
}

Sim_World :: struct {
	adj:        [64]u64,
	n_ports:    u16,
	bias:       [64]u8,
	fault_p0:   [64]i16, // -1 if none
	fault_p1:   [64]i16, // -1 if none (second fault for k+1=2)
	non_affine: bool,
}

sim_read :: proc "contextless" (ctx: rawptr, port_u: u16, x_mask: u64, probe_idx: u16) -> (u8, bool) {
	w := (^Sim_World)(ctx)
	u := int(port_u)
	rd: u8
	if w.non_affine {
		// Non-affine threshold sensor: y = (popcnt(x_mask) >= 2) ^ b (breaks all r parity-check probes!)
		rd = u8(1 if bits.count_ones(x_mask) >= 2 else 0) ~ w.bias[u]
	} else {
		rd = u8(bits.count_ones(w.adj[u] & x_mask) & 1) ~ w.bias[u]
	}
	if int(probe_idx) == int(w.fault_p0[u]) || int(probe_idx) == int(w.fault_p1[u]) {
		rd ~= 1
	}
	return rd, true
}

sim_emit :: proc "contextless" (ctx: rawptr, origin: u16, out257, out263: []u16) -> bool {
	w := (^Sim_World)(ctx)
	ch: echo.Echo_Chart_1216
	ch.n_ports = w.n_ports
	ch.origin_port = u8(origin)
	for i in 0 ..< int(w.n_ports) { ch.adj[i] = w.adj[i] }
	m257, m263: [echo.MOMENTS]u16
	echo.chart_predict_moments(&ch, &m257, &m263)
	copy(out257, m257[:])
	copy(out263, m263[:])
	return true
}

build_torus4x4 :: proc(w: ^Sim_World) {
	w.n_ports = 16
	for r in 0 ..< 4 {
		for col in 0 ..< 4 {
			u := r * 4 + col
			w.adj[u] = (u64(1) << uint(((r + 1) & 3) * 4 + col)) |
				(u64(1) << uint(((r + 3) & 3) * 4 + col)) |
				(u64(1) << uint(r * 4 + ((col + 1) & 3))) |
				(u64(1) << uint(r * 4 + ((col + 3) & 3)))
		}
	}
}

build_grid4x4 :: proc(w: ^Sim_World) {
	w.n_ports = 16
	for r in 0 ..< 4 {
		for col in 0 ..< 4 {
			u := r * 4 + col
			m: u64 = 0
			if r > 0 { m |= u64(1) << uint((r - 1) * 4 + col) }
			if r < 3 { m |= u64(1) << uint((r + 1) * 4 + col) }
			if col > 0 { m |= u64(1) << uint(r * 4 + col - 1) }
			if col < 3 { m |= u64(1) << uint(r * 4 + col + 1) }
			w.adj[u] = m
		}
	}
}

scramble_world :: proc(w: ^Sim_World, rng: ^r3.R3_Rng) {
	n := int(w.n_ports)
	perm: [64]int
	for i in 0 ..< n { perm[i] = i }
	for i := n - 1; i > 0; i -= 1 {
		j := int(r3.r3_rng_below(rng, u32(i + 1)))
		perm[i], perm[j] = perm[j], perm[i]
	}
	nadj: [64]u64
	for u in 0 ..< n {
		nu := perm[u]
		m := w.adj[u]
		for m != 0 {
			v := bits.count_trailing_zeros(m)
			nadj[nu] |= u64(1) << uint(perm[v])
			m &= m - 1
		}
	}
	w.adj = nadj
}

clear_faults :: proc(w: ^Sim_World) {
	w.non_affine = false
	for i in 0 ..< 64 { w.fault_p0[i] = -1; w.fault_p1[i] = -1 }
}

charts_match :: proc(w: ^Sim_World, c: ^echo.Echo_Chart_1216) -> bool {
	for i in 0 ..< int(w.n_ports) {
		if w.adj[i] != c.adj[i] { return false }
	}
	return true
}

main :: proc() {
	args := os.args[1:]
	if len(args) >= 2 && args[0] == "--verify-snapshot" {
		ok, root, count := r3.r3_verify_chain_file(args[1])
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

	obs := new(pr.Observer); defer free(obs)
	scr := new(pr.Fault_Scratch); defer free(scr)
	chart := new(echo.Echo_Chart_1216); defer free(chart)
	w := new(Sim_World); defer free(w)
	eth: echo.Echo_Thread

	ch := r3.R3_Chain{root = r3.R3_ORIGIN}
	recs: [dynamic]u8
	defer delete(recs)

	// =========================================================================
	// R3-G1 · Exhaustive Probe-Code Immunity (m = 1..16, all 1-fault slots)
	// =========================================================================
	g1_total := 0
	g1_fail := 0
	probes: [64]u64
	unk: [16]u8
	for i in 0 ..< 16 { unk[i] = u8(i) }
	for m in 1 ..= 16 {
		np := r3.r3_build_ft_probes(unk[:m], 1, probes[:])
		true_a := u64(0xB6D3) & ((u64(1) << uint(m)) - 1)
		true_b := u8((m + 1) & 1)
		for f_idx in 0 ..< np {
			g1_total += 1
			_ = pr.cal_init(obs, m)
			for pi in 0 ..< np {
				rd := u8(bits.count_ones(true_a & probes[pi]) & 1) ~ true_b
				if pi == f_idx { rd ~= 1 }
				_ = pr.cal_feed(obs, probes[pi], rd, 0, u8(pi))
			}
			for j in 0 ..< m {
				ver := pr.aegis_decide(obs, u64(1) << uint(j), 1, scr, 4096)
				want := u8((true_a >> uint(j)) & 1)
				if ver.outcome != .RESOLVED || ver.value != want { g1_fail += 1; break }
			}
		}
	}
	rec_g1 := r3.R3_Receipt_64{
		isomer_id      = .ISO_D_FULL_AUDIT,
		status         = .OK_CALIBRATED_GRAPH if g1_fail == 0 else .SILENT_WRONG_CHART,
		cal_probes     = u32(g1_total),
		faults_repaired = u16(g1_total - g1_fail),
		silent_miscal  = u16(g1_fail),
	}
	append_rec(&recs, &ch, &rec_g1)

	// =========================================================================
	// R3-G2 · Biased + 1-Fault/Port Scrambled 4x4 Torus & Grid (20 + 20 = 40)
	// =========================================================================
	echo_ok, iso_a_ok, iso_c_ok, iso_d_ok: int
	iso_a_cal, iso_c_cal, iso_d_cal: u64
	greedy_ok, greedy_tot: u32
	rng_g2 := r3.R3_Rng{0x3200_2026_1224}

	for topo in 0 ..< 2 {
		for _ in 0 ..< 20 {
			clear_faults(w)
			if topo == 0 { build_torus4x4(w) } else { build_grid4x4(w) }
			scramble_world(w, &rng_g2)
			for u in 0 ..< 16 {
				w.bias[u] = u8(r3.r3_rng_below(&rng_g2, 2))
				m_sym := 15 - u
				if m_sym > 0 {
					np_s := r3.r3_build_ft_probes(unk[:m_sym], 1, probes[:])
					w.fault_p0[u] = i16(r3.r3_rng_below(&rng_g2, u32(np_s)))
				}
			}
			port := r3.R3_Sensor_Port{ctx = w, n_ports = 16, read_affine_probe = sim_read, emit_linear_mod = sim_emit}

			_ = r3.r3_run_isomer(port, .ECHO_ONLY, 1, obs, scr, chart, &eth)
			if charts_match(w, chart) { echo_ok += 1 }

			ra := r3.r3_run_isomer(port, .ISO_A_SEQ_CAL, 1, obs, scr, chart, &eth)
			iso_a_cal += u64(ra.cal_probes)
			if ra.status == .OK_CERTIFIED_ISOMETRY && charts_match(w, chart) { iso_a_ok += 1 }

			rc := r3.r3_run_isomer(port, .ISO_C_SYM_FEEDBK, 1, obs, scr, chart, &eth)
			iso_c_cal += u64(rc.cal_probes)
			if rc.status == .OK_CERTIFIED_ISOMETRY && charts_match(w, chart) { iso_c_ok += 1 }

			rd := r3.r3_run_isomer(port, .ISO_D_FULL_AUDIT, 1, obs, scr, chart, &eth)
			iso_d_cal += u64(rd.cal_probes)
			if rd.status == .OK_CERTIFIED_ISOMETRY && charts_match(w, chart) {
				iso_d_ok += 1
				path: [64]u8
				for s in 0 ..< 16 {
					for d in 0 ..< 16 {
						greedy_tot += 1
						_, gok := echo.chart_greedy_route(chart, s, d, &path)
						if gok { greedy_ok += 1 }
					}
				}
			}
			rec := r3.R3_Receipt_64{
				chart_digest     = echo.chart_digest(chart),
				isomer_id        = .ISO_D_FULL_AUDIT,
				status           = rd.status,
				flags            = rd.flags | r3.R3_FLAG_BIASED_SENSOR | r3.R3_FLAG_FAULT_REPAIRED,
				n_ports          = 16,
				chart_dim        = rd.chart_dim,
				cal_probes       = rd.cal_probes,
				echo_probes      = rd.echo_probes,
				greedy_ok_pairs  = greedy_ok,
				greedy_tot_pairs = greedy_tot,
			}
			append_rec(&recs, &ch, &rec)
		}
	}

	// =========================================================================
	// R3-G3 · Over-Budget (k+1 = 2 Faults) Bidirectional Audit (100 Trials)
	// =========================================================================
	g3_aeg_caught := 0
	g3_pr_silent := 0
	g3_echo_caught := 0
	g3_echo_missed := 0
	rng_g3 := r3.R3_Rng{0x3300_2026_1224}

	for _ in 0 ..< 100 {
		clear_faults(w)
		build_torus4x4(w)
		scramble_world(w, &rng_g3)
		for u in 0 ..< 16 { w.bias[u] = u8(r3.r3_rng_below(&rng_g3, 2)) }
		// Pick a port u in 0..8 (enough unknown bits so 2 faults can miscorrect)
		fu := int(r3.r3_rng_below(&rng_g3, 9))
		np_f := r3.r3_build_ft_probes(unk[:15 - fu], 1, probes[:])
		p0 := int(r3.r3_rng_below(&rng_g3, u32(np_f)))
		p1 := int(r3.r3_rng_below(&rng_g3, u32(np_f)))
		if p1 == p0 { p1 = (p0 + 1) % np_f }
		w.fault_p0[fu] = i16(p0)
		w.fault_p1[fu] = i16(p1)
		port := r3.R3_Sensor_Port{ctx = w, n_ports = 16, read_affine_probe = sim_read, emit_linear_mod = sim_emit}

		rd := r3.r3_run_isomer(port, .ISO_D_FULL_AUDIT, 1, obs, scr, chart, &eth)
		if rd.status == .CAUGHT_OVERBUDGET_AEG {
			g3_aeg_caught += 1
		} else if !charts_match(w, chart) {
			g3_pr_silent += 1
			if rd.status == .CAUGHT_BY_ECHO_AUDIT {
				g3_echo_caught += 1
			} else {
				g3_echo_missed += 1
			}
		}
	}
	rec_g3 := r3.R3_Receipt_64{
		isomer_id     = .ISO_D_FULL_AUDIT,
		status        = .CAUGHT_BY_ECHO_AUDIT if g3_echo_caught > 0 else .OK_CALIBRATED_GRAPH,
		silent_miscal = u16(g3_pr_silent),
		audit_caught  = u16(g3_echo_caught),
		aux_digest    = u64(g3_aeg_caught) | (u64(g3_echo_missed) << 32),
	}
	append_rec(&recs, &ch, &rec_g3)

	// =========================================================================
	// R3-G4 · Mandatory Red-Marker Controls
	// =========================================================================
	// (1) Non-affine sensor y = (x0 & x1) ^ b on 10 trials
	nonaff_refused := 0
	for tr in 0 ..< 10 {
		clear_faults(w)
		build_torus4x4(w)
		w.non_affine = true
		w.bias[0] = u8(tr & 1)
		port := r3.R3_Sensor_Port{ctx = w, n_ports = 16, read_affine_probe = sim_read, emit_linear_mod = sim_emit}
		rd := r3.r3_run_isomer(port, .ISO_D_FULL_AUDIT, 1, obs, scr, chart, &eth)
		if rd.status == .CAUGHT_OVERBUDGET_AEG { nonaff_refused += 1 }
	}
	// (2) Residual far-edge blind spot: flip edge (17, 18) on a 20-port Line (>7 hops from origin 0)
	line_true: echo.Echo_Chart_1216
	line_bad: echo.Echo_Chart_1216
	line_true.n_ports = 20; line_bad.n_ports = 20
	for i in 0 ..< 19 {
		line_true.adj[i] |= u64(1) << uint(i + 1)
		line_true.adj[i + 1] |= u64(1) << uint(i)
	}
	line_bad.adj = line_true.adj
	line_bad.adj[17] ~= u64(1) << 18
	line_bad.adj[18] ~= u64(1) << 17
	lm257, lm263, bm257, bm263: [echo.MOMENTS]u16
	echo.chart_predict_moments(&line_true, &lm257, &lm263)
	echo.chart_predict_moments(&line_bad, &bm257, &bm263)
	far_edge_blind := (lm257 == bm257 && lm263 == bm263)

	rec_g4 := r3.R3_Receipt_64{
		isomer_id  = .ISO_D_FULL_AUDIT,
		status     = .SILENT_WRONG_CHART if far_edge_blind else .OK_CALIBRATED_GRAPH,
		aux_digest = u64(nonaff_refused) | (u64(1 if far_edge_blind else 0) << 32),
	}
	append_rec(&recs, &ch, &rec_g4)

	// =========================================================================
	// R3-G6 · Native p50/p95 timings (outside receipt chain!)
	// =========================================================================
	clear_faults(w)
	build_torus4x4(w)
	port_b := r3.R3_Sensor_Port{ctx = w, n_ports = 16, read_affine_probe = sim_read, emit_linear_mod = sim_emit}
	TN :: 64
	ta, tc, td: [TN]i64
	for i in 0 ..< TN {
		sw := time.tick_now()
		_ = r3.r3_run_isomer(port_b, .ISO_A_SEQ_CAL, 1, obs, scr, chart, &eth)
		ta[i] = time.duration_nanoseconds(time.tick_since(sw))

		sw = time.tick_now()
		_ = r3.r3_run_isomer(port_b, .ISO_C_SYM_FEEDBK, 1, obs, scr, chart, &eth)
		tc[i] = time.duration_nanoseconds(time.tick_since(sw))

		sw = time.tick_now()
		_ = r3.r3_run_isomer(port_b, .ISO_D_FULL_AUDIT, 1, obs, scr, chart, &eth)
		td[i] = time.duration_nanoseconds(time.tick_since(sw))
	}
	slice.sort(ta[:]); slice.sort(tc[:]); slice.sort(td[:])

	// Write binary receipt chain + JSON summary
	bin_path := strings.concatenate({out_dir, "\\r3_receipts.bin"}, context.temp_allocator)
	_ = os.write_entire_file(bin_path, recs[:])

	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, "{{\n")
	fmt.sbprintf(&b, "  \"attempt\": \"r3-a001\",\n")
	fmt.sbprintf(&b, "  \"receipt_count\": %d,\n", ch.tick)
	fmt.sbprintf(&b, "  \"chain_root\": \"0x%016x\",\n", ch.root)
	fmt.sbprintf(&b, "  \"receipts_bin_bytes\": %d,\n", len(recs))
	fmt.sbprintf(&b, "  \"structs\": {{\n")
	fmt.sbprintf(&b, "    \"R3_Receipt_64\": %d,\n", size_of(r3.R3_Receipt_64))
	fmt.sbprintf(&b, "    \"Pr_Observer\": %d,\n", size_of(pr.Observer))
	fmt.sbprintf(&b, "    \"Pr_Fault_Scratch\": %d,\n", size_of(pr.Fault_Scratch))
	fmt.sbprintf(&b, "    \"Echo_Chart_1216\": %d\n", size_of(echo.Echo_Chart_1216))
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g1_probe_code\": {{\"total_cases\": %d, \"failures\": %d}},\n", g1_total, g1_fail)
	fmt.sbprintf(&b, "  \"g2_scrambled\": {{\n")
	fmt.sbprintf(&b, "    \"echo_only_ok\": %d, \"iso_a_ok\": %d, \"iso_c_ok\": %d, \"iso_d_ok\": %d,\n", echo_ok, iso_a_ok, iso_c_ok, iso_d_ok)
	fmt.sbprintf(&b, "    \"iso_a_probes_per_graph\": %d, \"iso_c_probes_per_graph\": %d, \"iso_d_probes_per_graph\": %d,\n", iso_a_cal / 40, iso_c_cal / 40, iso_d_cal / 40)
	fmt.sbprintf(&b, "    \"greedy_ok_pairs\": %d, \"greedy_tot_pairs\": %d\n", greedy_ok, greedy_tot)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g3_overbudget\": {{\n")
	fmt.sbprintf(&b, "    \"aeg_caught\": %d, \"pr_silent\": %d, \"echo_audit_caught\": %d, \"echo_audit_missed\": %d\n",
		g3_aeg_caught, g3_pr_silent, g3_echo_caught, g3_echo_missed)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g4_controls\": {{\n")
	fmt.sbprintf(&b, "    \"non_affine_refused\": %d, \"line20_far_edge_blind\": %s\n",
		nonaff_refused, "true" if far_edge_blind else "false")
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"timings_ns\": {{\n")
	fmt.sbprintf(&b, "    \"iso_a_p50_ns\": %d, \"iso_a_p95_ns\": %d,\n", pct_ns(ta[:], 50), pct_ns(ta[:], 95))
	fmt.sbprintf(&b, "    \"iso_c_p50_ns\": %d, \"iso_c_p95_ns\": %d,\n", pct_ns(tc[:], 50), pct_ns(tc[:], 95))
	fmt.sbprintf(&b, "    \"iso_d_p50_ns\": %d, \"iso_d_p95_ns\": %d\n", pct_ns(td[:], 50), pct_ns(td[:], 95))
	fmt.sbprintf(&b, "  }}\n")
	fmt.sbprintf(&b, "}}\n")

	sum_path := strings.concatenate({out_dir, "\\R3-SUMMARY.json"}, context.temp_allocator)
	_ = os.write_entire_file(sum_path, transmute([]u8)strings.to_string(b))

	fmt.printf("R3_RUN_OK receipts=%d bytes=%d root=0x%016x\n", ch.tick, len(recs), ch.root)
	fmt.printf("G1 PROBE_CODE: total=%d fail=%d\n", g1_total, g1_fail)
	fmt.printf("G2 SCRAMBLED: echo=%d/40 A=%d/40(%d) C=%d/40(%d) D=%d/40(%d) greedy=%d/%d\n",
		echo_ok, iso_a_ok, iso_a_cal/40, iso_c_ok, iso_c_cal/40, iso_d_ok, iso_d_cal/40, greedy_ok, greedy_tot)
	fmt.printf("G3 OVERBUDGET: aeg=%d pr_silent=%d echo_caught=%d echo_missed=%d\n",
		g3_aeg_caught, g3_pr_silent, g3_echo_caught, g3_echo_missed)
	fmt.printf("G4 CONTROLS: nonaff_ref=%d/10 line20_far_edge_blind=%v\n", nonaff_refused, far_edge_blind)
}
