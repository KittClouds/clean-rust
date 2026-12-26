package pantheon_r1_cli

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import echo   "../../../../echomantia/src"
import hidden "../../../../echomantia/world"
import r1     "../src"

// Instrumented wrapper holding the hidden world + independent scalar/vector counters.
// src/ NEVER sees this struct or hidden.World!
R1_Host :: struct {
	world:         hidden.World,
	scalar_probes: u32,
	vector_calls:  u32,
	epoch:         u64,
}

@(private)
host_linear_mod :: proc(ctx: rawptr, source, receiver: u16, law: echo.Drive_Law, out257, out263: []u16) -> bool {
	h := cast(^R1_Host)ctx
	h.scalar_probes += 1
	p := hidden.world_port(&h.world)
	return p.emit_linear_mod(p.ctx, source, receiver, law, out257, out263)
}

@(private)
host_wave :: proc(ctx: rawptr, spec: echo.Wave_Spec, out: []i32) -> (sat_hits: u32, ok: bool) {
	h := cast(^R1_Host)ctx
	h.scalar_probes += 1
	p := hidden.world_port(&h.world)
	return p.emit_wave(p.ctx, spec, out)
}

@(private)
host_flash :: proc(ctx: rawptr, port: u16) -> (lit: u64, ok: bool) {
	h := cast(^R1_Host)ctx
	h.scalar_probes += 1
	p := hidden.world_port(&h.world)
	return p.emit_1hop_flash(p.ctx, port)
}

@(private)
host_shell :: proc(ctx: rawptr, center: u16, start: echo.Shell_Start, pulse: u16, out: []u64) -> bool {
	h := cast(^R1_Host)ctx
	h.scalar_probes += 1
	p := hidden.world_port(&h.world)
	return p.emit_clamped_shell(p.ctx, center, start, pulse, out)
}

@(private)
host_coinc :: proc(ctx: rawptr, u, v: u16) -> (mass, interaction: u32, ok: bool) {
	h := cast(^R1_Host)ctx
	h.scalar_probes += 1
	p := hidden.world_port(&h.world)
	return p.emit_coincidence(p.ctx, u, v)
}

@(private)
host_vec_eval :: proc "contextless" (ctx: rawptr, x, y: []i64) -> bool {
	h := cast(^R1_Host)ctx
	if int(h.world.n) != len(x) || len(x) != len(y) { return false }
	h.vector_calls += 1
	for u in 0 ..< h.world.n {
		sum: i64 = 0
		for rest := h.world.adj[u]; rest != 0; rest &= rest - 1 {
			sum += x[r1.r1_lowest_port(rest)]
		}
		y[u] = sum
	}
	return true
}

@(private)
host_epoch :: proc "contextless" (ctx: rawptr) -> u64 {
	return (cast(^R1_Host)ctx).epoch
}

make_host_port :: proc(h: ^R1_Host) -> r1.R1_Port {
	return r1.R1_Port{
		probe = echo.Probe_Port{
			ctx                = h,
			n_ports            = u16(h.world.n),
			emit_linear_mod    = host_linear_mod,
			emit_wave          = host_wave,
			emit_1hop_flash    = host_flash,
			emit_clamped_shell = host_shell,
			emit_coincidence   = host_coinc,
		},
		eval_linear_vec = host_vec_eval,
		op_epoch        = host_epoch,
	}
}

chart_eq_world :: proc(c: ^echo.Echo_Chart_1216, w: ^hidden.World) -> bool {
	if int(c.n_ports) != w.n { return false }
	for u in 0 ..< w.n {
		if c.adj[u] != w.adj[u] { return false }
	}
	return true
}

acquire_chart :: proc(w: ^hidden.World) -> echo.Echo_Chart_1216 {
	h := R1_Host{world = w^, epoch = 1}
	p := make_host_port(&h)
	c: echo.Echo_Chart_1216
	eth: echo.Echo_Thread
	echo.chart_acquire(p.probe, 0, &c, &eth)
	return c
}

make_cayley_z2_4 :: proc(gens: [4]int, add_1_6: bool) -> (w: hidden.World) {
	w.n = 16
	for u in 0 ..< 16 {
		for g in gens {
			hidden.link(&w, u, u ~ g)
		}
	}
	if add_1_6 {
		hidden.toggle(&w, 1, 6)
	}
	return w
}

make_far_cayley :: proc(after: bool) -> (w: hidden.World) {
	line := hidden.box(16, 1, 1, false)
	gens := [4]int{2, 5, 8, 12} if after else [4]int{1, 6, 8, 12}
	cay := make_cayley_z2_4(gens, true)
	return hidden.join_rooms(line, cay, 15, 0)
}

verify_receipt_chain_file :: proc(path: string) -> bool {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil || len(data) < 64 || (len(data) & 63) != 0 {
		if err == nil { delete(data) }
		return false
	}
	defer delete(data)
	count := len(data) >> 6
	prev: u64 = 0
	for i in 0 ..< count {
		rec: r1.R1_Receipt_64
		mem.copy(&rec, &data[i * 64], 64)
		if rec.tick_u64 != u64(i + 1) { return false }
		if r1.r1_receipt_root(prev, &rec) != rec.origin_root { return false }
		prev = rec.origin_root
	}
	return true
}

push_rec :: proc(list: ^[dynamic]r1.R1_Receipt_64, rec: r1.R1_Receipt_64) {
	append(list, rec)
}

r1_cli_main :: proc() -> int {
	args := os.args[1:]
	out_dir := "C:/orraea-odin-target/pantheon/runs/r1-a001"
	verify_path := ""
	do_bench := false

	i := 0
	for i < len(args) {
		switch args[i] {
		case "--out":
			if i + 1 < len(args) { i += 1; out_dir = args[i] }
		case "--verify-snapshot":
			if i + 1 < len(args) { i += 1; verify_path = args[i] }
		case "--bench":
			do_bench = true
		}
		i += 1
	}

	if len(verify_path) > 0 {
		if !verify_receipt_chain_file(verify_path) {
			fmt.eprintf("VERIFY_SNAPSHOT_FAIL %s\n", verify_path)
			return 4
		}
		fmt.printf("VERIFY_SNAPSHOT_OK %s\n", verify_path)
		return 0
	}

	if os.make_directory_all(out_dir) != nil {
		fmt.eprintf("MKDIR_FAIL %s\n", out_dir)
		return 2
	}

	sc: r1.R1_Scratch
	rth: r1.R1_Thread
	eth: echo.Echo_Thread
	recs := make([dynamic]r1.R1_Receipt_64)
	defer delete(recs)

	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n")
	fmt.sbprintf(&sb, "  \"schema\": \"pantheon-r1-a001-summary-v1\",\n")
	fmt.sbprintf(&sb, "  \"campaign\": \"pantheon-r1\",\n")
	fmt.sbprintf(&sb, "  \"attempt\": \"r1-a001\",\n")
	fmt.sbprintf(&sb, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")

	// ── 1. Exact 4 echomantia blind-spot cases ──────────────────────────────
	Case :: struct { name: string, before: hidden.World, after: hidden.World }
	tree30_b := hidden.binary_tree(30)
	tree30_a := tree30_b
	hidden.toggle(&tree30_a, 13, 28)
	hidden.toggle(&tree30_a, 14, 28)
	line20_b := hidden.box(20, 1, 1, false)
	line20_far := line20_b; hidden.toggle(&line20_far, 7, 8)
	line20_near := line20_b; hidden.toggle(&line20_near, 6, 7)

	cases := [4]Case{
		{"same_spectrum_swap",     hidden.rook(), hidden.shrikhande()},
		{"leaf_moved_to_a_twin",   tree30_b,      tree30_a},
		{"cut_beyond_seven_steps", line20_b,      line20_far},
		{"cut_at_seven_steps",     line20_b,      line20_near},
	}

	fmt.sbprintf(&sb, "  \"blind_spots\": [\n")
	for cs, ci in cases {
		cs_b := cs.before
		cs_a := cs.after
		base_chart := acquire_chart(&cs_b)

		ce := base_chart; he := R1_Host{world = cs_a, epoch = 1}; pe := make_host_port(&he)
		re := r1.r1_run_echo_only(&pe, &ce, &eth, &rth); push_rec(&recs, re)
		ok_e := chart_eq_world(&ce, &cs_a)

		ca := base_chart; ha := R1_Host{world = cs_a, epoch = 1}; pa := make_host_port(&ha)
		ra := r1.r1_run_iso_a_seq(&pa, &ca, &sc, &rth); push_rec(&recs, ra)
		det_a := (ra.status != .OK_CLEAN)

		cb := base_chart; hb := R1_Host{world = cs_a, epoch = 1}; pb := make_host_port(&hb)
		rb, _ := r1.r1_run_iso_b_reg(&pb, &cb, &sc, &rth); push_rec(&recs, rb)
		det_b := (rb.status != .OK_CLEAN)

		cc := base_chart; hc := R1_Host{world = cs_a, epoch = 1}; pc := make_host_port(&hc)
		rc := r1.r1_run_iso_c_feedback(&pc, &cc, &sc, &rth); push_rec(&recs, rc)
		ok_c := chart_eq_world(&cc, &cs_a)

		cd := base_chart; hd := R1_Host{world = cs_a, epoch = 1}; pd := make_host_port(&hd)
		rd := r1.r1_run_iso_d_parallel(&pd, &cd, &sc, &eth, &rth); push_rec(&recs, rd)
		ok_d := chart_eq_world(&cd, &cs_a)

		comma := "," if ci + 1 < len(cases) else ""
		fmt.sbprintf(&sb,
			"    {{\"name\": \"%s\", \"n_ports\": %d, \"remap_sc\": %d, \"echo\": {{\"ok\": %v, \"sc\": %d, \"status\": \"%s\"}}, \"iso_a\": {{\"det\": %v, \"vec\": %d, \"status\": \"%s\"}}, \"iso_b\": {{\"det\": %v, \"vec\": %d, \"edges\": %d, \"ambig\": %d}}, \"iso_c\": {{\"ok\": %v, \"vec\": %d, \"sc\": %d}}, \"iso_d\": {{\"ok\": %v, \"vec\": %d, \"sc\": %d, \"t_diff\": %d}}}}%s\n",
			cs.name, cs.before.n, cs.before.n + 1,
			ok_e, re.scalar_probes, re.status,
			det_a, ra.vector_calls, ra.status,
			det_b, rb.vector_calls, rb.edges_peeled, rb.ambig_rows,
			ok_c, rc.vector_calls, rc.scalar_probes,
			ok_d, rd.vector_calls, rd.scalar_probes, rd.t_diff_echo, comma)
	}
	fmt.sbprintf(&sb, "  ],\n")

	// ── 2. Bidirectional Emergence Adversary (Z_2^4 Cayley Swap) ────────────
	cay_b := make_cayley_z2_4({1, 6, 8, 12}, true)
	cay_a := make_cayley_z2_4({2, 5, 8, 12}, true)
	cay_chart := acquire_chart(&cay_b)

	hb_c := R1_Host{world = cay_a, epoch = 1}; pb_c := make_host_port(&hb_c)
	cb_c := cay_chart
	rb_c, mab_c := r1.r1_run_iso_b_reg(&pb_c, &cb_c, &sc, &rth); push_rec(&recs, rb_c)

	hc_c := R1_Host{world = cay_a, epoch = 1}; pc_c := make_host_port(&hc_c)
	cc_c := cay_chart
	rc_c := r1.r1_run_iso_c_feedback(&pc_c, &cc_c, &sc, &rth); push_rec(&recs, rc_c)
	cay_c_ok := chart_eq_world(&cc_c, &cay_a)

	he_c := R1_Host{world = cay_a, epoch = 1}; pe_c := make_host_port(&he_c)
	ce_c := cay_chart
	re_c := r1.r1_run_echo_only(&pe_c, &ce_c, &eth, &rth); push_rec(&recs, re_c)
	cay_e_ok := chart_eq_world(&ce_c, &cay_a)

	hd_c := R1_Host{world = cay_a, epoch = 1}; pd_c := make_host_port(&hd_c)
	cd_c := cay_chart
	rd_c := r1.r1_run_iso_d_parallel(&pd_c, &cd_c, &sc, &eth, &rth); push_rec(&recs, rd_c)
	cay_d_ok := chart_eq_world(&cd_c, &cay_a)

	fmt.sbprintf(&sb,
		"  \"cayley_adversary\": {{\"n_ports\": 16, \"iso_b_located\": %d, \"iso_b_ambig\": %d, \"iso_b_max_abs_base\": %d, \"iso_c_ok\": %v, \"iso_c_vec\": %d, \"echo_ok\": %v, \"echo_sc\": %d, \"iso_d_ok\": %v, \"iso_d_t_diff\": %d, \"iso_d_vec\": %d, \"iso_d_sc\": %d}},\n",
		rb_c.edges_peeled, rb_c.ambig_rows, mab_c, cay_c_ok, rc_c.vector_calls,
		cay_e_ok, re_c.scalar_probes, cay_d_ok, rd_c.t_diff_echo, rd_c.vector_calls, rd_c.scalar_probes)

	// ── 3. Opposite-Sign Adjacent-Twin Ghost-Edge Control (port 28, 12/13) ──
	gw_b := hidden.box(32, 1, 1, false)
	hidden.link(&gw_b, 28, 12)
	gw_a := gw_b
	hidden.toggle(&gw_a, 28, 12)
	hidden.toggle(&gw_a, 28, 13)
	g_chart := acquire_chart(&gw_b)

	hg_b := R1_Host{world = gw_a, epoch = 1}; pg_b := make_host_port(&hg_b)
	cg_b := g_chart
	rg_b, _ := r1.r1_run_iso_b_reg(&pg_b, &cg_b, &sc, &rth); push_rec(&recs, rg_b)
	ghost_fired := (rg_b.flags & r1.R1_FLAG_GHOST_GUARD_FIRED) != 0

	hg_d := R1_Host{world = gw_a, epoch = 1}; pg_d := make_host_port(&hg_d)
	cg_d := g_chart
	rg_d := r1.r1_run_iso_d_parallel(&pg_d, &cg_d, &sc, &eth, &rth); push_rec(&recs, rg_d)
	ghost_d_ok := chart_eq_world(&cg_d, &gw_a)

	fmt.sbprintf(&sb,
		"  \"ghost_twin_control\": {{\"ghost_guard_fired\": %v, \"iso_b_status\": \"%s\", \"iso_b_edges\": %d, \"iso_b_ambig\": %d, \"iso_d_ok\": %v, \"iso_d_vec\": %d, \"iso_d_sc\": %d}},\n",
		ghost_fired, rg_b.status, rg_b.edges_peeled, rg_b.ambig_rows, ghost_d_ok, rg_d.vector_calls, rg_d.scalar_probes)

	// ── 4. Held-Out Stress Benchmark (250 Trials, Fixed Seeds) ──────────────
	rng := hidden.Rng{0x20261223_0001}
	q6 := hidden.cube(6)
	q6_edges: [256][2]int; n_q6e := 0
	q6_non: [2048][2]int; n_q6n := 0
	for u in 0 ..< 64 {
		for v in u + 1 ..< 64 {
			if ((q6.adj[u] >> uint(v)) & 1) == 1 {
				q6_edges[n_q6e] = {u, v}; n_q6e += 1
			} else if n_q6n < 2048 {
				q6_non[n_q6n] = {u, v}; n_q6n += 1
			}
		}
	}
	l32 := hidden.box(32, 1, 1, false)
	t31 := hidden.binary_tree(31)

	q6_chart := acquire_chart(&q6)
	l32_chart := acquire_chart(&l32)
	t31_chart := acquire_chart(&t31)

	Suite_Stat :: struct {
		name:     string,
		n_trials: int,
		echo_ok:  int, echo_sc: u64,
		iso_d_ok: int, d_vec: u64, d_sc: u64, d_vec_max: u32, d_sc_max: u32,
		remap_sc: int,
	}
	stats := [5]Suite_Stat{
		{name = "q6_1cut",      n_trials = 50, remap_sc = 65},
		{name = "q6_2cut",      n_trials = 50, remap_sc = 65},
		{name = "q6_1cut_1add", n_trials = 50, remap_sc = 65},
		{name = "line32_far",   n_trials = 50, remap_sc = 33},
		{name = "tree31_move",  n_trials = 50, remap_sc = 32},
	}

	for s_idx in 0 ..< 5 {
		for _ in 0 ..< 50 {
			mut: hidden.World
			base_c: echo.Echo_Chart_1216
			switch s_idx {
			case 0:
				mut = q6; base_c = q6_chart
				e := q6_edges[hidden.rng_below(&rng, n_q6e)]
				hidden.toggle(&mut, e[0], e[1])
			case 1:
				mut = q6; base_c = q6_chart
				i1 := hidden.rng_below(&rng, n_q6e)
				i2 := hidden.rng_below(&rng, n_q6e)
				for i2 == i1 { i2 = hidden.rng_below(&rng, n_q6e) }
				hidden.toggle(&mut, q6_edges[i1][0], q6_edges[i1][1])
				hidden.toggle(&mut, q6_edges[i2][0], q6_edges[i2][1])
			case 2:
				mut = q6; base_c = q6_chart
				e1 := q6_edges[hidden.rng_below(&rng, n_q6e)]
				e2 := q6_non[hidden.rng_below(&rng, n_q6n)]
				hidden.toggle(&mut, e1[0], e1[1])
				hidden.toggle(&mut, e2[0], e2[1])
			case 3:
				mut = l32; base_c = l32_chart
				k := 10 + hidden.rng_below(&rng, 19) // d in [10..28] > 7
				hidden.toggle(&mut, k, k + 1)
			case 4:
				mut = t31; base_c = t31_chart
				// Move a random leaf (15..30) to a different parent (0..14)
				leaf := 15 + hidden.rng_below(&rng, 16)
				old_p := (leaf - 1) >> 1
				new_p := hidden.rng_below(&rng, 15)
				for new_p == old_p { new_p = hidden.rng_below(&rng, 15) }
				hidden.toggle(&mut, old_p, leaf)
				hidden.toggle(&mut, new_p, leaf)
			}

			echo_stress_rth: r1.R1_Thread
			ce := base_c; he := R1_Host{world = mut, epoch = 1}; pe := make_host_port(&he)
			re := r1.r1_run_echo_only(&pe, &ce, &eth, &echo_stress_rth)
			if chart_eq_world(&ce, &mut) { stats[s_idx].echo_ok += 1 }
			stats[s_idx].echo_sc += u64(re.scalar_probes)

			cd := base_c; hd := R1_Host{world = mut, epoch = 1}; pd := make_host_port(&hd)
			rd := r1.r1_run_iso_d_parallel(&pd, &cd, &sc, &eth, &rth)
			if chart_eq_world(&cd, &mut) { stats[s_idx].iso_d_ok += 1 }
			stats[s_idx].d_vec += u64(rd.vector_calls)
			stats[s_idx].d_sc += u64(rd.scalar_probes)
			if rd.vector_calls > stats[s_idx].d_vec_max { stats[s_idx].d_vec_max = rd.vector_calls }
			if rd.scalar_probes > stats[s_idx].d_sc_max { stats[s_idx].d_sc_max = rd.scalar_probes }
			push_rec(&recs, rd)
		}
	}

	fmt.sbprintf(&sb, "  \"stress_250\": [\n")
	for st, si in stats {
		comma := "," if si + 1 < len(stats) else ""
		fmt.sbprintf(&sb,
			"    {{\"name\": \"%s\", \"trials\": %d, \"remap_sc\": %d, \"echo_ok\": %d, \"echo_sc_sum\": %d, \"iso_d_ok\": %d, \"d_vec_sum\": %d, \"d_sc_sum\": %d, \"d_vec_max\": %d, \"d_sc_max\": %d}}%s\n",
			st.name, st.n_trials, st.remap_sc, st.echo_ok, st.echo_sc, st.iso_d_ok, st.d_vec, st.d_sc, st.d_vec_max, st.d_sc_max, comma)
	}
	fmt.sbprintf(&sb, "  ],\n")

	// ── 5. Mandatory Residual Negative Control (Far >7-hop Cayley Swap) ─────
	fc_b := make_far_cayley(false)
	fc_a := make_far_cayley(true)
	fc_chart := acquire_chart(&fc_b)
	hf := R1_Host{world = fc_a, epoch = 1}; pf := make_host_port(&hf)
	cf := fc_chart
	rf := r1.r1_run_iso_d_parallel(&pf, &cf, &sc, &eth, &rth); push_rec(&recs, rf)
	far_cay_repaired := chart_eq_world(&cf, &fc_a)

	// Mitigation check: 1 extra deterministic random sign-plane probe D(s)
	hf2 := R1_Host{world = fc_a, epoch = 1}; pf2 := make_host_port(&hf2)
	cf2 := fc_chart
	det_rand, mab_rand, vc_rand := r1.r1_extra_random_sign_detect(&pf2, &cf2, &sc, 0xCAFE_BABE_2026)

	fmt.sbprintf(&sb,
		"  \"residual_far_cayley\": {{\"n_ports\": 32, \"iso_d_status\": \"%s\", \"iso_d_t_diff\": %d, \"iso_d_repaired\": %v, \"iso_d_vec\": %d, \"iso_d_sc\": %d, \"rand_sign_detected\": %v, \"rand_sign_max_abs\": %d, \"rand_sign_vec\": %d}},\n",
		rf.status, rf.t_diff_echo, far_cay_repaired, rf.vector_calls, rf.scalar_probes, det_rand, mab_rand, vc_rand)

	// ── 6. Native p50/p95 Latency Measurements (ISO_A, ISO_B, ISO_C, ISO_D) ─
	if do_bench {
		N_IT :: 200
		la, lb, lc, ld: [N_IT]f64
		bench_w := tree30_a
		bench_c := acquire_chart(&tree30_b)
		bench_rth: r1.R1_Thread
		bench_eth: echo.Echo_Thread
		for k in 0 ..< N_IT {
			t0 := time.tick_now()
			c1 := bench_c; h1 := R1_Host{world = bench_w, epoch = 1}; p1 := make_host_port(&h1)
			_ = r1.r1_run_iso_a_seq(&p1, &c1, &sc, &bench_rth)
			la[k] = time.duration_microseconds(time.tick_since(t0))

			t0 = time.tick_now()
			c2 := bench_c; h2 := R1_Host{world = bench_w, epoch = 1}; p2 := make_host_port(&h2)
			_, _ = r1.r1_run_iso_b_reg(&p2, &c2, &sc, &bench_rth)
			lb[k] = time.duration_microseconds(time.tick_since(t0))

			t0 = time.tick_now()
			c3 := bench_c; h3 := R1_Host{world = bench_w, epoch = 1}; p3 := make_host_port(&h3)
			_ = r1.r1_run_iso_c_feedback(&p3, &c3, &sc, &bench_rth)
			lc[k] = time.duration_microseconds(time.tick_since(t0))

			t0 = time.tick_now()
			c4 := bench_c; h4 := R1_Host{world = bench_w, epoch = 1}; p4 := make_host_port(&h4)
			_ = r1.r1_run_iso_d_parallel(&p4, &c4, &sc, &bench_eth, &bench_rth)
			ld[k] = time.duration_microseconds(time.tick_since(t0))
		}
		slice.sort(la[:]); slice.sort(lb[:]); slice.sort(lc[:]); slice.sort(ld[:])
		fmt.sbprintf(&sb,
			"  \"timings_us\": {{\"iters\": %d, \"iso_a_p50\": %.2f, \"iso_a_p95\": %.2f, \"iso_b_p50\": %.2f, \"iso_b_p95\": %.2f, \"iso_c_p50\": %.2f, \"iso_c_p95\": %.2f, \"iso_d_p50\": %.2f, \"iso_d_p95\": %.2f}},\n",
			N_IT, la[100], la[190], lb[100], lb[190], lc[100], lc[190], ld[100], ld[190])
	}

	fmt.sbprintf(&sb, "  \"receipt_count\": %d,\n", len(recs))
	fmt.sbprintf(&sb, "  \"chain_root\": \"%016x\"\n", rth.root)
	fmt.sbprintf(&sb, "}}\n")

	sum_txt := strings.to_string(sb)
	if os.write_entire_file(fmt.tprintf("%s/R1-SUMMARY.json", out_dir), transmute([]u8)sum_txt) != nil {
		return 3
	}
	raw_recs := ([^]u8)(raw_data(recs[:]))[:len(recs) * size_of(r1.R1_Receipt_64)]
	if os.write_entire_file(fmt.tprintf("%s/r1_receipts.bin", out_dir), raw_recs) != nil {
		return 3
	}
	fmt.printf("R1_RUN_OK receipts=%d bytes=%d root=%016x\n", len(recs), len(raw_recs), rth.root)
	return 0
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	rc := r1_cli_main()
	leaks := len(track.allocation_map)
	bad_frees := len(track.bad_free_array)
	mem.tracking_allocator_destroy(&track)
	fmt.printf("MEM leaks=%d bad_frees=%d\n", leaks, bad_frees)
	if rc != 0 { os.exit(rc) }
	if leaks != 0 || bad_frees != 0 { os.exit(11) }
}
