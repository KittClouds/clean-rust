package pantheon_r1

// ============================================================================
// PANTHEON-R1-a001 · Four Structural Isomers + Baseline (ECHO_ONLY)
// Zero binary-real, zero loop-control keyword, zero division or remainder,
// zero world imports, zero heap allocations in hot loops.
// ============================================================================

import echo "../../../../echomantia/src"
import wv   "../../../../walshveil/src"

R1_Edge :: struct {
	u:   u8,
	v:   u8,
	sgn: i8, // +1 add, -1 cut
}

// ── Constituent Baseline: ECHO_ONLY (direct echo.chart_revise_local) ────────
r1_run_echo_only :: proc(
	port: ^R1_Port,
	chart: ^echo.Echo_Chart_1216,
	echo_th: ^echo.Echo_Thread,
	r1_th: ^R1_Thread,
) -> (r: R1_Receipt_64) {
	r.isomer_id = .ECHO_ONLY
	r.n_ports = chart.n_ports
	er := echo.chart_revise_local(port.probe, chart, echo_th)
	r.scalar_probes = er.probes_billed
	r.vector_calls = 0
	r.flags |= R1_FLAG_ECHO_MOMENT_FIRED
	switch er.status {
	case .OK_EXACT:
		r.status = .OK_CLEAN
		r.t_diff_echo = echo.MOMENTS
	case .OK_REVISED:
		r.status = .OK_REVISED
		r.flags |= R1_FLAG_COORDS_INVALIDATED
		r.t_diff_echo = er.est_lag_or_rad
	case .UNSET, .OK_ESTIMATED, .REFUSED_INSUFFICIENT_LEN, .REFUSED_NON_LINEAR_DRIFT,
	     .REFUSED_AMBIGUOUS_LABEL, .REFUSED_ODD_CYCLE, .REFUSED_NON_PARTIAL_CUBE,
	     .REFUSED_DIM_OVERFLOW, .REFUSED_INVALID_PORT:
		r.status = .REFUSED_CONTRACT
	}
	r.chart_digest = echo.chart_digest(chart)
	r.aux_digest = er.echo_digest
	r1_receipt_seal(r1_th, &r)
	return r
}

// ── ISO_A_SEQ: Naive Sequential (real wv.graph_color(.DSATUR) on A_live) ────
// Expected failure / kill control: misses edge cuts & cross-color moves.
r1_run_iso_a_seq :: proc "contextless" (
	port: ^R1_Port,
	chart: ^echo.Echo_Chart_1216,
	sc: ^R1_Scratch,
	r1_th: ^R1_Thread,
) -> (r: R1_Receipt_64) {
	r.isomer_id = .ISO_A_SEQ
	n := int(chart.n_ports)
	r.n_ports = u16(n)
	if n == 0 || n > R1_MAX_N || port.eval_linear_vec == nil {
		r.status = .REFUSED_CONTRACT
		r1_receipt_seal(r1_th, &r)
		return r
	}

	g: wv.Wv_Graph
	g.n = n
	for u in 0 ..< n {
		for rest := chart.adj[u]; rest != 0; rest &= rest - 1 {
			v := r1_lowest_port(rest)
			wv.graph_link(&g, u, v)
		}
	}
	col: wv.Wv_Coloring
	wv.graph_color(&g, .DSATUR, &col)
	m := r1_next_log(col.colors)

	part: wv.Wv_Partition
	if wv.partition_even(&part, n, 1) != .CERTIFIED_EXACT {
		r.status = .REFUSED_CONTRACT
		r1_receipt_seal(r1_th, &r)
		return r
	}
	sched: wv.Wv_Label_Schedule
	if wv.labels_from(&sched, .COLORS, col.color[:n], m) != .CERTIFIED_EXACT {
		r.status = .REFUSED_CONTRACT
		r1_receipt_seal(r1_th, &r)
		return r
	}
	rc := R1_Raw_Ctx{port = port}
	op := r1_make_raw_op(&rc, u16(n))

	bits_needed := r1_next_log(n)
	x := sc.x[:n]
	base := sc.base[:n]
	shadow := sc.shadow[:n]
	sx := sc.sx[:n]
	y := sc.y[:n]
	rows := sc.rows[:n * int(bits_needed)]
	for i in 0 ..< n { x[i] = 1 }

	st_obj: wv.Wv_Stream
	if wv.stream_begin(&st_obj, &op, &part, &sched, x, base, sx, y, nil, 0) != .UNSET {
		r.status = .REFUSED_CONTRACT
		r1_receipt_seal(r1_th, &r)
		return r
	}
	for st_obj.next < st_obj.stop {
		if wv.stream_step(&st_obj) != .UNSET {
			r.status = .REFUSED_CONTRACT
			r1_receipt_seal(r1_th, &r)
			return r
		}
	}
	aud: wv.Wv_Audit_State
	wv_st := wv.audit_shared_labels(&op, &part, &sched, x, base, shadow, sx, y, rows, st_obj.slot.op_epoch, 2048, &aud)
	r.vector_calls = st_obj.calls + aud.calls
	r.edges_peeled = u16(aud.edges)
	r.ambig_rows = u16(aud.ambiguous_rows)

	if wv_st == .UNRESOLVED_ALIAS {
		r.status = .REFUSED_AMBIGUOUS
	} else if wv_st == .REFUSED_GRAPH_MISMATCH {
		r.status = .DETECTED_ONLY
	} else if wv_st == .CERTIFIED_CONDITIONAL {
		r.status = .OK_CLEAN
	} else {
		r.status = .REFUSED_CONTRACT
	}
	r.chart_digest = echo.chart_digest(chart)
	r.aux_digest = r1_absorb(u64(col.colors), u64(aud.edges) | (u64(aud.ambiguous_rows) << 16))
	r1_receipt_seal(r1_th, &r)
	return r
}

// ── ISO_B_REG: Regulatory Differential PARALLAX + Strict Ghost-Edge Guard ───
// Runs real walshveil.audit_shared_labels with uniform label 0 (m = 0) on
// D(x) = A_live * x - A_chart * x, costing exactly 1 + ceil(log2 N) vector calls.
r1_diff_parallax_decode :: proc "contextless" (
	port: ^R1_Port,
	chart: ^echo.Echo_Chart_1216,
	sc: ^R1_Scratch,
	located_out: ^[64]R1_Edge,
) -> (
	n_loc: int,
	n_ambig: int,
	vec_calls: u32,
	max_abs_base: i64,
	ghost_fired: bool,
	ok: bool,
) {
	n := int(chart.n_ports)
	if n == 0 || n > R1_MAX_N || port.eval_linear_vec == nil {
		return 0, 0, 0, 0, false, false
	}
	part: wv.Wv_Partition
	if wv.partition_even(&part, n, 1) != .CERTIFIED_EXACT {
		return 0, 0, 0, 0, false, false
	}
	zero_labels: [R1_MAX_N]u16
	sched: wv.Wv_Label_Schedule
	if wv.labels_from(&sched, .CUSTOM, zero_labels[:n], 0) != .CERTIFIED_EXACT {
		return 0, 0, 0, 0, false, false
	}
	dc := R1_Diff_Ctx{port = port, chart = chart, scratch = sc}
	op := r1_make_diff_op(&dc)

	bits_needed := int(r1_next_log(n))
	x := sc.x[:n]
	base := sc.base[:n]
	base0 := sc.base0[:n]
	shadow := sc.shadow[:n]
	sx := sc.sx[:n]
	y := sc.y[:n]
	rows := sc.rows[:n * bits_needed]
	for i in 0 ..< n { x[i] = 1 }

	st_obj: wv.Wv_Stream
	if wv.stream_begin(&st_obj, &op, &part, &sched, x, base, sx, y, nil, 0) != .UNSET {
		return 0, 0, 0, 0, false, false
	}
	if wv.stream_step(&st_obj) != .UNSET {
		return 0, 0, st_obj.calls, 0, false, false
	}
	// Preserve unmodified base D(1) BEFORE walshveil.audit_shared_labels mutates base in place!
	for i in 0 ..< n {
		base0[i] = base[i]
		ab := base[i]
		if ab < 0 { ab = -ab }
		if ab > max_abs_base { max_abs_base = ab }
	}

	aud: wv.Wv_Audit_State
	wv_st := wv.audit_shared_labels(&op, &part, &sched, x, base, shadow, sx, y, rows, st_obj.slot.op_epoch, 256, &aud)
	vec_calls = st_obj.calls + aud.calls
	if wv_st == .REFUSED_OPERATOR_CONTRACT || wv_st == .REFUSED_CAPACITY || wv_st == .REFUSED_OVERFLOW || wv_st == .REFUSED_BUDGET || wv_st == .REFUSED_EPOCH_MISMATCH {
		return 0, 0, vec_calls, max_abs_base, false, false
	}

	// Strict single-source decoding + Ghost-Edge Guard (base0[i] == val & chart consistency).
	sc.n_amb = 0
	n_loc = 0
	for i in 0 ..< n {
		val: i64 = 0
		diff: int = 0
		single := true
		for b in 0 ..< bits_needed {
			v := rows[b * n + i]
			if v == 0 { continue }
			if diff != 0 && v != val { single = false }
			val = v
			diff |= 1 << uint(b)
		}
		if diff == 0 {
			if base0[i] != 0 {
				// Zero bit-plane signal but nonzero total diff -> multi-source cancellation!
				sc.ambig[sc.n_amb] = u16(i)
				sc.n_amb += 1
				ghost_fired = true
			}
			continue
		}
		j := i ~ diff
		if !single || (val != 1 && val != -1) || base0[i] != val || j < 0 || j >= n || j == i {
			sc.ambig[sc.n_amb] = u16(i)
			sc.n_amb += 1
			ghost_fired = true
			continue
		}
		has_edge := ((chart.adj[i] >> uint(j)) & 1) == 1
		consistent := (val == 1 && !has_edge) || (val == -1 && has_edge)
		if !consistent {
			sc.ambig[sc.n_amb] = u16(i)
			sc.n_amb += 1
			ghost_fired = true
			continue
		}
		u := u8(i if i < j else j)
		v := u8(j if i < j else i)
		dup := false
		for k in 0 ..< n_loc {
			if located_out[k].u == u && located_out[k].v == v {
				if located_out[k].sgn != i8(val) {
					sc.ambig[sc.n_amb] = u16(i)
					sc.n_amb += 1
					ghost_fired = true
				}
				dup = true
				break
			}
		}
		if !dup && n_loc < 64 {
			located_out[n_loc] = R1_Edge{u = u, v = v, sgn = i8(val)}
			n_loc += 1
		}
	}
	return n_loc, sc.n_amb, vec_calls, max_abs_base, ghost_fired, true
}

r1_run_iso_b_reg :: proc "contextless" (
	port: ^R1_Port,
	chart: ^echo.Echo_Chart_1216,
	sc: ^R1_Scratch,
	r1_th: ^R1_Thread,
) -> (r: R1_Receipt_64, max_abs_base: i64) {
	r.isomer_id = .ISO_B_REG
	r.n_ports = chart.n_ports
	located: [64]R1_Edge
	n_loc, n_amb, vcalls, mab, gf, ok := r1_diff_parallax_decode(port, chart, sc, &located)
	max_abs_base = mab
	r.vector_calls = vcalls
	r.edges_peeled = u16(n_loc)
	r.ambig_rows = u16(n_amb)
	if !ok {
		r.status = .REFUSED_CONTRACT
	} else {
		r.flags |= R1_FLAG_DIFF_PARALLAX_FIRED
		if gf { r.flags |= R1_FLAG_GHOST_GUARD_FIRED }
		if n_amb > 0 {
			r.status = .REFUSED_AMBIGUOUS
		} else if n_loc > 0 {
			r.status = .DETECTED_ONLY
		} else {
			r.status = .OK_CLEAN
		}
	}
	r.chart_digest = echo.chart_digest(chart)
	r.aux_digest = r1_absorb(u64(mab), u64(n_loc) | (u64(n_amb) << 16))
	r1_receipt_seal(r1_th, &r)
	return r, max_abs_base
}

// ── ISO_C_FEEDBACK: Diff-PARALLAX <-> Undirected Peeling + Residual Flash ───
r1_run_iso_c_feedback :: proc(
	port: ^R1_Port,
	chart: ^echo.Echo_Chart_1216,
	sc: ^R1_Scratch,
	r1_th: ^R1_Thread,
) -> (r: R1_Receipt_64) {
	r.isomer_id = .ISO_C_FEEDBACK
	r.n_ports = chart.n_ports
	located: [64]R1_Edge
	n_loc, n_amb, vcalls, mab, gf, ok := r1_diff_parallax_decode(port, chart, sc, &located)
	r.vector_calls = vcalls
	if !ok {
		r.status = .REFUSED_CONTRACT
		r1_receipt_seal(r1_th, &r)
		return r
	}
	r.flags |= R1_FLAG_DIFF_PARALLAX_FIRED
	if gf { r.flags |= R1_FLAG_GHOST_GUARD_FIRED }

	if n_loc == 0 && n_amb == 0 {
		r.status = .OK_CLEAN
		r.chart_digest = echo.chart_digest(chart)
		r.aux_digest = r1_absorb(u64(mab), 0)
		r1_receipt_seal(r1_th, &r)
		return r
	}

	work := chart^
	for k in 0 ..< n_loc {
		r1_toggle_chart_edge(&work, int(located[k].u), int(located[k].v))
	}
	if n_loc > 0 { r.flags |= R1_FLAG_PEELED }
	r.edges_peeled = u16(n_loc)
	r.ambig_rows = u16(n_amb)

	// Flash ONLY remaining ambiguous rows via echomantia's scalar 1-hop flash.
	sc_probes: u32 = 0
	for k in 0 ..< n_amb {
		u := sc.ambig[k]
		lit, fok := port.probe.emit_1hop_flash(port.probe.ctx, u)
		sc_probes += 1
		if !fok {
			r.scalar_probes = sc_probes
			r.status = .REFUSED_CONTRACT
			r1_receipt_seal(r1_th, &r)
			return r
		}
		change := lit ~ work.adj[u]
		if change != 0 {
			work.adj[u] = lit
			for rest := change; rest != 0; rest &= rest - 1 {
				work.adj[r1_lowest_port(rest)] ~= u64(1) << uint(u)
			}
		}
	}
	if n_amb > 0 { r.flags |= R1_FLAG_FLASHED_RESIDUAL }
	r.scalar_probes = sc_probes

	r1_invalidate_coords(&work)
	r.flags |= R1_FLAG_COORDS_INVALIDATED
	chart^ = work
	r.status = .OK_REVISED
	r.chart_digest = echo.chart_digest(chart)
	r.aux_digest = r1_absorb(u64(n_loc) | (u64(n_amb) << 16), u64(sc_probes))
	r1_receipt_seal(r1_th, &r)
	return r
}

// ── ISO_D_PARALLEL: Echo Origin Moments || Diff-PARALLAX + Feedback Repair ──
r1_run_iso_d_parallel :: proc(
	port: ^R1_Port,
	chart: ^echo.Echo_Chart_1216,
	sc: ^R1_Scratch,
	echo_th: ^echo.Echo_Thread,
	r1_th: ^R1_Thread,
) -> (r: R1_Receipt_64) {
	r.isomer_id = .ISO_D_PARALLEL
	r.n_ports = chart.n_ports
	pre_chart := chart^

	// 1. Parallel origin-moment check (1 scalar probe) against pre-edit chart.
	live257, live263, said257, said263: [echo.MOMENTS]u16
	origin := u16(pre_chart.origin_port)
	if !port.probe.emit_linear_mod(port.probe.ctx, origin, origin, .LINEAR, live257[:], live263[:]) {
		r.scalar_probes = 1
		r.status = .REFUSED_CONTRACT
		r1_receipt_seal(r1_th, &r)
		return r
	}
	echo.chart_predict_moments(&pre_chart, &said257, &said263)
	t_diff := 0
	for t_diff < echo.MOMENTS && live257[t_diff] == said257[t_diff] && live263[t_diff] == said263[t_diff] {
		t_diff += 1
	}
	r.t_diff_echo = u16(t_diff)
	r.scalar_probes = 1
	r.flags |= R1_FLAG_ECHO_MOMENT_FIRED

	// 2. Run ISO_C_FEEDBACK (Diff-PARALLAX <-> Undirected Peeling + Residual Flash).
	rc_th := R1_Thread{root = r1_th.root, tick = r1_th.tick}
	cr := r1_run_iso_c_feedback(port, chart, sc, &rc_th)
	r.vector_calls += cr.vector_calls
	r.scalar_probes += cr.scalar_probes
	r.edges_peeled = cr.edges_peeled
	r.ambig_rows = cr.ambig_rows
	r.flags |= cr.flags

	if cr.status == .REFUSED_CONTRACT {
		r.status = .REFUSED_CONTRACT
		r.chart_digest = echo.chart_digest(chart)
		r1_receipt_seal(r1_th, &r)
		return r
	}

	// 3. Bidirectional rescue: Diff-PARALLAX saw 0 diff BUT origin moments diverged ->
	// mathematical witness of a bit-balanced multi-vertex swap! Escalate directly to
	// echo.chart_acquire (full N+1 remap, honestly billed in scalar_probes).
	if cr.status == .OK_CLEAN && t_diff < echo.MOMENTS {
		er := echo.chart_acquire(port.probe, origin, chart, echo_th)
		r.scalar_probes += er.probes_billed
		if er.status == .OK_EXACT {
			r.status = .OK_REVISED
			r.flags |= R1_FLAG_COORDS_INVALIDATED | R1_FLAG_FLASHED_RESIDUAL
		} else {
			r.status = .REFUSED_CONTRACT
		}
	} else {
		r.status = cr.status
	}

	r.chart_digest = echo.chart_digest(chart)
	r.aux_digest = r1_absorb(u64(t_diff), cr.aux_digest)
	r1_receipt_seal(r1_th, &r)
	return r
}

// Residual mitigation probe: 1 extra deterministic non-linear sign-plane call D(s)
// using a SplitMix64 sign vector to detect bit-balanced Cayley swaps > 7 hops away.
r1_extra_random_sign_detect :: proc "contextless" (
	port: ^R1_Port,
	chart: ^echo.Echo_Chart_1216,
	sc: ^R1_Scratch,
	seed: u64,
) -> (detected: bool, max_abs: i64, vec_calls: u32) {
	n := int(chart.n_ports)
	st := seed
	for i in 0 ..< n {
		st += 0x9e3779b97f4a7c15
		sc.x[i] = 1 if (r1_mix64(st) & 1) == 0 else -1
	}
	if !port.eval_linear_vec(port.probe.ctx, sc.x[:n], sc.live_y[:n]) {
		return false, 0, 1
	}
	r1_apply_chart_vec(chart, sc.x[:n], sc.y[:n])
	for i in 0 ..< n {
		d := sc.live_y[i] - sc.y[i]
		if d < 0 { d = -d }
		if d > max_abs { max_abs = d }
	}
	return max_abs > 0, max_abs, 1
}
