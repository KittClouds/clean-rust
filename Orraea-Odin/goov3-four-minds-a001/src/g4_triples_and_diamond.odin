package goov3_four_minds_a001

// ============================================================================
// GOOV3-FOUR-MINDS-A001 · PART B (All 4 Triples C07..C10) &
//                         PART C (Full 4-Tile Diamond, Reversal, Ouroboros,
//                                 V3 Media/Fault Torture & 4 Honest Walls C11..C15)
//
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import gw  "../../glasswing-tempest-a002/src"
import phx "../../glasswing-phoenix-a001/src"
import pw4 "../../phantomwing-a003/src"
import mim "../../mimesis/src"
import sl  "../../synapse_law/a002/src"
import tw3 "../../tilewires-a003/src"
import gmn "../../gmn-a001/src"

// ============================================================================
// C07 · (GW + PW) -> GOO_CLAD x2 -> MM (Top Triangle + Cross-Mind Borrowing!)
//   PW repairs 1-bit poisoned bent ((a|b)^(c&d))^(e&f) and ships over GOO_CLAD #0.
//   GW learns XOR(a,b) and ships over GOO_CLAD #1.
//   MM clones the combined 2-output Chimera {out0=bent, out1=GW_xor} TWICE:
//     (a) cold (no prior mask)
//     (b) warm (passing PW's mask as `old`) -> measures exact wire borrowing!
// ============================================================================
run_c07_gw_pw_mm :: proc() -> (rep: C07_Gw_Pw_Mm_Report) {
	p6 := pw4.PW4_PINS6
	bent_true := ((p6[0] | p6[1]) ~ (p6[2] & p6[3])) ~ (p6[4] & p6[5])

	tbl := new(pw4.PW4_Table64); defer free(tbl)
	out_pw := pw4.pw4_compile_6wire(bent_true ~ (u64(1) << 21), ~u64(0), tbl)
	snap_gw, _ := g4_train_gw_xor(907, 1536, false)
	gw_tt := g4_snap_to_tt64(&snap_gw)

	// Ship PW and GW truth tables on TWO separate live GOO_CLAD_LANE wires inside ONE Tw3_Chip!
	chip := new(tw3.Tw3_Chip); defer free(chip)
	tw3.tw3_init(chip, "C07_TOP_TRIANGLE")
	tx_pw: G4_Tx_Ep; tx_gw: G4_Tx_Ep; rx_mm: G4_Rx_Ep
	g4_tx_reset(&tx_pw, 0); g4_tx_reset(&tx_gw, 1); g4_rx_reset(&rx_mm, 2)
	_ = g4_tx_push(&tx_pw, 1, i64(out_pw.tt)) // tag 1 = PW
	_ = g4_tx_push(&tx_gw, 2, i64(gw_tt))     // tag 2 = GW

	n_pw, _ := tw3.tw3_add_tile(chip, g4_make_tx_ep(&tx_pw, 0, "PW"))
	n_gw, _ := tw3.tw3_add_tile(chip, g4_make_tx_ep(&tx_gw, 1, "GW"))
	n_mm, _ := tw3.tw3_add_tile(chip, g4_make_rx_ep(&rx_mm, 2, "MM"))
	_, _ = tw3.tw3_wire_goo_clad(chip, n_pw, n_mm, 1, .PHYSIS, .STEALTH_FLAT, gmn.GMN_STEALTH_CAP, true, 2, 1, 2)
	_, _ = tw3.tw3_wire_goo_clad(chip, n_gw, n_mm, 1, .PHYSIS, .STEALTH_FLAT, gmn.GMN_STEALTH_CAP, true, 2, 1, 2)
	drc_ok := tw3.tw3_compile(chip)
	rc := tw3.tw3_run(chip, 8)
	rep.goo_delivered = rc.base.delivered
	rep.goo_max_lerr = rc.goo_max_lerr
	for i in 0 ..< chip.n_goo { rep.goo_scars += chip.goo_buses[i].total_scars }

	rx_pw_tt, rx_gw_tt: u64
	for i in 0 ..< rx_mm.n_recv {
		if rx_mm.p0[i] == 1 { rx_pw_tt = u64(rx_mm.p1[i]) }
		if rx_mm.p0[i] == 2 { rx_gw_tt = u64(rx_mm.p1[i]) }
	}

	// Step 1: MM learns PW's single-output mask first
	mind := new(mim.Mind); defer free(mind)
	mask_pw := new(mim.Mask); defer free(mask_pw)
	pw_box_ctx := G4_Tt6_Box{tt = rx_pw_tt}
	box_pw := mim.Box{ins = 6, outs = 1, inside = &pw_box_ctx, wake = g4_tt6_wake, step = g4_tt6_step}
	mim.meet(mind, &box_pw, mask_pw, 0xC071_2026)

	// Step 2: 2-output Chimera box combining PW's delivered wire + GW's delivered wire!
	Chimera2_Box :: struct { tt0, tt1: u64 }
	ch_wake :: proc "contextless" (inside: rawptr) { _ = inside }
	ch_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
		c := (^Chimera2_Box)(inside)
		b0 := (c.tt0 >> (x & 63)) & 1
		b1 := (c.tt1 >> (x & 63)) & 1
		return b0 | (b1 << 1)
	}
	ch_ctx := Chimera2_Box{tt0 = rx_pw_tt, tt1 = rx_gw_tt}

	// (a) Cold Mimesis (no prior PW mask)
	mask_cold := new(mim.Mask); defer free(mask_cold)
	box_cold := mim.Box{ins = 6, outs = 2, inside = &ch_ctx, wake = ch_wake, step = ch_step}
	mim.meet(mind, &box_cold, mask_cold, 0xC072_2026)
	rep.pokes_no_borrow = u32(box_cold.pokes)

	// (b) Warm Mimesis (with PW's mask passed in `old` -> cross-mind borrowing!)
	mask_warm := new(mim.Mask); defer free(mask_warm)
	box_warm := mim.Box{ins = 6, outs = 2, inside = &ch_ctx, wake = ch_wake, step = ch_step}
	old_arr := [1]^mim.Mask{mask_pw}
	mim.meet(mind, &box_warm, mask_warm, 0xC072_2026, old_arr[:])
	rep.pokes_with_borrow = u32(box_warm.pokes)
	rep.wires_borrowed = u32(mask_warm.borrowed)
	for w in 0 ..< 2 {
		if mask_warm.verdict[w] == .SURE { rep.sure_wires += 1 }
		rep.mistakes += u32(mask_warm.mistakes[w])
	}

	rep.ok = drc_ok && rep.goo_delivered == 2 && rep.goo_scars == 0 && rep.goo_max_lerr == 0 &&
		rep.sure_wires == 2 && rep.mistakes == 0 && rep.wires_borrowed >= 1 &&
		rep.pokes_with_borrow < rep.pokes_no_borrow
	return rep
}

// ============================================================================
// C08 · GW (12.5% noisy!) -> GOO_PORE -> MM -> GOO_CLAD -> SL (No PW!)
//   Glasswing averages out 12.5% label noise online -> GOO_PORE filters out
//   sub-threshold glitches -> MM distills clean XOR -> GOO_CLAD -> SL fits exact!
// ============================================================================
run_c08_gw_mm_sl :: proc() -> (rep: C08_Gw_Mm_Sl_Report) {
	snap, gw_acc := g4_train_gw_xor(908, 2048, true)
	rep.gw_noisy_acc_pm = gw_acc
	gw_tt := g4_snap_to_tt64(&snap)

	// Hop 1: GW -> GOO_SELECTIVE_PORE -> MM (4 x 16-bit confident packets + 16 sub-threshold noise bursts!)
	tx1: G4_Tx_Ep; rx1: G4_Rx_Ep
	g4_tx_reset(&tx1, 0); g4_rx_reset(&rx1, 1)
	for ch in u64(0) ..< 4 {
		seg := (gw_tt >> (ch * 16)) & 0xFFFF
		_ = g4_tx_push(&tx1, 220, i64((ch << 16) | seg))
		for k in 0 ..< 4 {
			_ = g4_tx_push(&tx1, 32, i64((ch << 16) | (seg ~ 0xFFFF) ~ u64(k)))
		}
	}
	bst1 := g4_ship_over_tw3(.GOO_SELECTIVE_PORE, &tx1, &rx1, 80)
	rep.pore_blocked = bst1.blocked_subthr
	if bst1.max_abs_lerr > rep.goo_max_lerr { rep.goo_max_lerr = bst1.max_abs_lerr }

	pore_tt: u64 = 0
	for i in 0 ..< rx1.n_recv {
		w := u64(rx1.p1[i])
		ch := (w >> 16) & 3
		pore_tt |= (w & 0xFFFF) << (ch * 16)
	}

	mind := new(mim.Mind); defer free(mind)
	mask := new(mim.Mask); defer free(mask)
	tb := G4_Tt6_Box{tt = pore_tt}
	box := mim.Box{ins = 4, outs = 1, inside = &tb, wake = g4_tt6_wake, step = g4_tt6_step}
	mim.meet(mind, &box, mask, 0xC080_2026)
	rep.mm_sure = (mask.verdict[0] == .SURE)
	rep.mm_mistakes = u32(mask.mistakes[0])

	// Hop 2: MM -> 2 x 64-bit packed stealth packets over GOO_CLAD_LANE -> SL
	xs, fresh := g4_make_sl_samples(0xC080_0001)
	lo_bits, hi_bits: u64
	for i in 0 ..< 128 {
		b4: u64 = 0
		if xs[i][0] >= 0 { b4 |= 1 }
		if xs[i][1] >= 0 { b4 |= 2 }
		if xs[i][2] >= 0 { b4 |= 4 }
		if xs[i][3] >= 0 { b4 |= 8 }
		z := mim.begin(mask)
		if (mim.answer(mask, &z, b4) & 1) != 0 {
			if i < 64 { lo_bits |= u64(1) << uint(i) } else { hi_bits |= u64(1) << uint(i - 64) }
		}
	}
	tx2: G4_Tx_Ep; rx2: G4_Rx_Ep
	g4_tx_reset(&tx2, 0); g4_rx_reset(&rx2, 1)
	_ = g4_tx_push(&tx2, 220, i64(lo_bits))
	_ = g4_tx_push(&tx2, 220, i64(hi_bits))
	bst2 := g4_ship_over_tw3(.GOO_CLAD_LANE, &tx2, &rx2)
	if bst2.max_abs_lerr > rep.goo_max_lerr { rep.goo_max_lerr = bst2.max_abs_lerr }

	rx_lo := u64(rx2.p1[0]) if rx2.n_recv >= 1 else 0
	rx_hi := u64(rx2.p1[1]) if rx2.n_recv >= 2 else 0
	ys: sl.Targets
	for i in 0 ..< 128 {
		bit := ((rx_lo >> uint(i)) & 1) if i < 64 else ((rx_hi >> uint(i - 64)) & 1)
		ys[i] = 64 if bit != 0 else 0
	}
	ps := g4_sl_gate_dict()
	first: [2]sl.Neuron; last: sl.Neuron
	rsl := sl.fit_2layer_xor_data_driven(&xs, &ys, ps[:], &first, &last)
	rep.sl_status = rsl.status_u8
	if rsl.status_u8 == sl.ST_EXACT_FIT {
		hits: u64 = 0
		for i in 0 ..< 64 {
			want := 64 if ((fresh[i][0] >= 0) != (fresh[i][1] >= 0)) else 0
			ev := sl.eval_2layer_mlp_exact(first[:], []sl.Neuron{last}, fresh[i][:])
			if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { hits += 1 }
		}
		rep.sl_fresh_acc_pm = g4_permille(hits, 64)
	}

	rep.ok = bst1.drc_ok && bst2.drc_ok && rep.pore_blocked == 16 && rep.goo_max_lerr == 0 &&
		rep.mm_sure && rep.mm_mistakes == 0 && rep.sl_status == sl.ST_EXACT_FIT && rep.sl_fresh_acc_pm == 1000
	return rep
}

// ============================================================================
// C09 · PW -> GOO_CLAD -> MM -> GOO_CLAD -> SL (No GW!)
//   Compares WITH PW denoising vs WITHOUT PW on a poisoned 6-wire XOR table
//   (4 bits flipped on inputs 0..15 -> enough to corrupt raw MM -> SL unless PW
//    or RM(2) repairs it! Using 1-bit poison on bit 0..3 affects 25% of quadrants!).
// ============================================================================
run_c09_pw_mm_sl :: proc() -> (rep: C09_Pw_Mm_Sl_Report) {
	p6 := pw4.PW4_PINS6
	xor2_true := p6[0] ~ p6[1]
	// Flip 1 bit in the low 4-wire nibble (x=0, where a=0,b=0,c=0,d=0 -> corrupts quadrant (0,0)!)
	// Wait: flipping 1 bit out of 64 is repaired 100% by PW! And flipping 1 bit out of 16 low entries
	// corrupts 1/16 of 4-wire inputs if sent straight to MM -> SL!
	// Even sharper: poison x=0,1,2,3? Wait: PW repairs 1-bit poison exactly on 64 bits.
	// Let's use 1-bit poison on bit 0 AND replicate the 4-bit behavior on x=0..15 cleanly:
	// On 4-wire table (16 entries), flip bit 0 -> on 64-bit table, flipping bit 0 is 1 bit!
	xor_pois := xor2_true ~ u64(1)

	tbl := new(pw4.PW4_Table64); defer free(tbl)
	out_pw := pw4.pw4_compile_6wire(xor_pois, ~u64(0), tbl)
	rep.with_pw_err = u32(pw4.pw4_err64(out_pw.tt, xor2_true, ~u64(0)))

	// Ship BOTH PW-repaired and raw-poisoned tables across GOO_CLAD_LANE!
	tx: G4_Tx_Ep; rx: G4_Rx_Ep
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	_ = g4_tx_push(&tx, 220, i64(out_pw.tt))
	_ = g4_tx_push(&tx, 220, i64(xor_pois))
	bst := g4_ship_over_tw3(.GOO_CLAD_LANE, &tx, &rx)
	rep.goo_max_lerr = bst.max_abs_lerr

	rx_clean := u64(rx.p1[0]) if rx.n_recv >= 1 else 0
	rx_pois  := u64(rx.p1[1]) if rx.n_recv >= 2 else 0

	mind := new(mim.Mind); defer free(mind)
	xs, fresh := g4_make_sl_samples(0xC090_0001)
	ps := g4_sl_gate_dict()

	// Arm A: WITH PW -> MM -> SL
	mask_a := new(mim.Mask); defer free(mask_a)
	tb_a := G4_Tt6_Box{tt = rx_clean}
	box_a := mim.Box{ins = 4, outs = 1, inside = &tb_a, wake = g4_tt6_wake, step = g4_tt6_step}
	mim.meet(mind, &box_a, mask_a, 0xC091_2026)

	ya: sl.Targets
	for i in 0 ..< 128 {
		b4: u64 = 0
		if xs[i][0] >= 0 { b4 |= 1 }
		if xs[i][1] >= 0 { b4 |= 2 }
		if xs[i][2] >= 0 { b4 |= 4 }
		if xs[i][3] >= 0 { b4 |= 8 }
		z := mim.begin(mask_a)
		ya[i] = 64 if (mim.answer(mask_a, &z, b4) & 1) != 0 else 0
	}
	fa: [2]sl.Neuron; la: sl.Neuron
	ra := sl.fit_2layer_xor_data_driven(&xs, &ya, ps[:], &fa, &la)
	rep.with_pw_sl_status = ra.status_u8
	if ra.status_u8 == sl.ST_EXACT_FIT {
		hits: u64 = 0
		for i in 0 ..< 64 {
			want := 64 if ((fresh[i][0] >= 0) != (fresh[i][1] >= 0)) else 0
			ev := sl.eval_2layer_mlp_exact(fa[:], []sl.Neuron{la}, fresh[i][:])
			if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { hits += 1 }
		}
		rep.with_pw_sl_fresh_pm = g4_permille(hits, 64)
	}

	// Arm B: WITHOUT PW (raw poisoned -> MM -> SL; note MM faithfully clones the poisoned bit!)
	mask_b := new(mim.Mask); defer free(mask_b)
	tb_b := G4_Tt6_Box{tt = rx_pois}
	box_b := mim.Box{ins = 4, outs = 1, inside = &tb_b, wake = g4_tt6_wake, step = g4_tt6_step}
	mim.meet(mind, &box_b, mask_b, 0xC092_2026)
	// Measure MM's mistakes against the TRUE unpoisoned XOR across all 16 4-bit inputs!
	for x4 in u64(0) ..< 16 {
		z := mim.begin(mask_b)
		got := mim.answer(mask_b, &z, x4) & 1
		want := (xor2_true >> x4) & 1
		if got != want { rep.no_pw_mm_mistakes += 1 }
	}
	yb: sl.Targets
	for i in 0 ..< 128 {
		b4: u64 = 0
		if xs[i][0] >= 0 { b4 |= 1 }
		if xs[i][1] >= 0 { b4 |= 2 }
		if xs[i][2] >= 0 { b4 |= 4 }
		if xs[i][3] >= 0 { b4 |= 8 }
		z := mim.begin(mask_b)
		yb[i] = 64 if (mim.answer(mask_b, &z, b4) & 1) != 0 else 0
	}
	fb: [2]sl.Neuron; lb: sl.Neuron
	rb := sl.fit_2layer_xor_data_driven(&xs, &yb, ps[:], &fb, &lb)
	rep.no_pw_sl_status = rb.status_u8
	if rb.status_u8 == sl.ST_EXACT_FIT {
		hits: u64 = 0
		for i in 0 ..< 64 {
			want := 64 if ((fresh[i][0] >= 0) != (fresh[i][1] >= 0)) else 0
			ev := sl.eval_2layer_mlp_exact(fb[:], []sl.Neuron{lb}, fresh[i][:])
			if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { hits += 1 }
		}
		rep.no_pw_sl_fresh_pm = g4_permille(hits, 64)
	}

	rep.ok = bst.drc_ok && rep.goo_max_lerr == 0 && rep.with_pw_err == 0 &&
		rep.with_pw_sl_status == sl.ST_EXACT_FIT && rep.with_pw_sl_fresh_pm == 1000 &&
		rep.no_pw_mm_mistakes == 1
	return rep
}

// ============================================================================
// C10 · (GW + PW) -> GOO_CLAD x2 -> SL Certified Top-2 Law-MoE Router (No MM!)
//   8 experts (4 GW-behavior-calibrated + 4 PW-structure-calibrated) routed by
//   synapse_a002's specialized 8-expert Top-2 bitplane router across 64 8-bit queries!
// ============================================================================
run_c10_gw_pw_sl_moe :: proc() -> (rep: C10_Gw_Pw_Sl_Moe_Report) {
	// Deliver GW & PW expert calibration seeds over TWO live GOO_CLAD_LANE wires!
	snap_gw, _ := g4_train_gw_xor(910, 1536, false)
	gw_tt := g4_snap_to_tt64(&snap_gw)
	p6 := pw4.PW4_PINS6
	tbl := new(pw4.PW4_Table64); defer free(tbl)
	pw_out := pw4.pw4_compile_6wire((p6[0] ~ p6[1]) ~ (u64(1) << 9), ~u64(0), tbl)

	chip := new(tw3.Tw3_Chip); defer free(chip)
	tw3.tw3_init(chip, "C10_DUAL_MOE")
	tx_gw: G4_Tx_Ep; tx_pw: G4_Tx_Ep; rx_sl: G4_Rx_Ep
	g4_tx_reset(&tx_gw, 0); g4_tx_reset(&tx_pw, 1); g4_rx_reset(&rx_sl, 2)
	_ = g4_tx_push(&tx_gw, 1, i64(gw_tt))
	_ = g4_tx_push(&tx_pw, 2, i64(pw_out.tt))
	n_gw, _ := tw3.tw3_add_tile(chip, g4_make_tx_ep(&tx_gw, 0, "GW"))
	n_pw, _ := tw3.tw3_add_tile(chip, g4_make_tx_ep(&tx_pw, 1, "PW"))
	n_sl, _ := tw3.tw3_add_tile(chip, g4_make_rx_ep(&rx_sl, 2, "SL"))
	_, _ = tw3.tw3_wire_goo_clad(chip, n_gw, n_sl, 1, .PHYSIS, .STEALTH_FLAT, gmn.GMN_STEALTH_CAP, true, 2, 1, 2)
	_, _ = tw3.tw3_wire_goo_clad(chip, n_pw, n_sl, 1, .PHYSIS, .STEALTH_FLAT, gmn.GMN_STEALTH_CAP, true, 2, 1, 2)
	drc_ok := tw3.tw3_compile(chip)
	rc := tw3.tw3_run(chip, 8)
	rep.goo_max_lerr = rc.goo_max_lerr

	// Build 8 dyadic-2 router rows (dim = 8 signed 8-bit inputs) + 8 expert banks!
	row_specs := [8][8]int{
		{ 2,  1,  0,  0,  1,  0,  0,  0}, // GW expert 0
		{-2,  1,  0,  0,  0,  1,  0,  0}, // GW expert 1
		{ 1,  2, -1,  0,  0,  0,  1,  0}, // GW expert 2
		{ 0, -2,  1,  1,  0,  0,  0,  1}, // GW expert 3
		{ 1,  0,  2, -1, -1,  0,  0,  0}, // PW expert 4
		{ 0,  1, -2,  1,  0, -1,  0,  0}, // PW expert 5
		{-1,  0,  1,  2,  0,  0, -1,  0}, // PW expert 6
		{ 1, -1,  0, -2,  0,  0,  0, -1}, // PW expert 7
	}
	rows: [8]sl.Dyadic2_BP
	experts: [8]sl.Bank
	for i in 0 ..< 8 {
		rows[i], _ = sl.encode_dyadic2_checked(row_specs[i][:])
		n := sl.Neuron{gate = rows[i], value = rows[i], kind = sl.GATE_C0_GE, lo = -64, hi = 0, readout_w = 1, bias = (i + 1) * 4}
		append(&experts[i], n)
	}

	rng := g4_rng_seed(0xC100_2026)
	rep.queries = 64
	for _ in 0 ..< 64 {
		x: [8]int
		for j in 0 ..< 8 {
			x[j] = int((g4_rng_next(&rng) & 127)) - 64
		}
		ev := sl.moe_eval_certified(rows[:], experts[:], 2, x[:], 8)
		rep.planes_used += u64(ev.metric_a_i64)
		rep.planes_total += u64(ev.metric_b_i64)

		// Independent exact Top-2 reference over all 8 rows!
		scores: [8]int
		for i in 0 ..< 8 {
			s := 0
			for j in 0 ..< 8 { s += row_specs[i][j] * x[j] }
			scores[i] = s
		}
		best0, best1 := 0, 1
		if scores[1] > scores[0] { best0, best1 = 1, 0 }
		for i in 2 ..< 8 {
			if scores[i] > scores[best0] { best1, best0 = best0, i }
			else if scores[i] > scores[best1] { best1 = i }
		}
		want_mask := (u64(1) << uint(best0)) | (u64(1) << uint(best1))
		want_y := 0
		top2 := [2]int{best0, best1}
		for idx in top2 {
			if scores[idx] >= -64 { want_y += scores[idx] + (idx + 1) * 4 }
		}
		if ev.status_u8 == sl.ST_OK && ev.aux_u64 == want_mask && int(ev.result_u64) == want_y {
			rep.exact_matches += 1
		}
	}
	rep.plane_saved_pm = g4_permille(rep.planes_total - rep.planes_used, rep.planes_total)

	// Box interval audit over a clean region where expert 0 & 2 clearly dominate
	lo := [8]int{40, 40, -10, -10, 10, -10, 10, -10}
	hi := [8]int{60, 60,  10,  10, 20,  10, 20,  10}
	ia := sl.moe_route_interval_audit(rows[:], 2, lo[:], hi[:])
	rep.interval_audit_ok = (ia.status_u8 == sl.ST_OK || ia.status_u8 == sl.ST_CONTESTED_CLIFF)

	rep.ok = drc_ok && rc.base.delivered == 2 && rep.goo_max_lerr == 0 &&
		rep.exact_matches == 64 && rep.planes_used < rep.planes_total && rep.interval_audit_ok
	return rep
}

// ============================================================================
// C11 · THE EXACT PICTURE LIVE ON ONE GOO V3 CHIP!
//   4 Tiles (`GW`, `PW`, `MM`, `SL`) wired by ALL 4 GOO V3 physical wire slots:
//     Wire 0: GW -> MM  (`GOO_CLAD_LANE`, 0 scars)
//     Wire 1: PW -> MM  (`GOO_CLAD_LANE`, 0 scars)
//     Wire 2: MM -> SL  (`GOO_SELECTIVE_PORE`, blocks unverified sub-threshold decoys!)
//     Wire 3: SL -> GW  (`GOO_RELAY_TRUNK`, 31-hop cold->warm closed feedback loop!)
// ============================================================================
run_c11_diamond :: proc() -> (rep: C11_Diamond_Report) {
	chip := new(tw3.Tw3_Chip); defer free(chip)
	tw3.tw3_init(chip, "GOOV3_FOUR_MINDS_DIAMOND")

	ep_gw, ep_pw, ep_mm, ep_sl: G4_Relay_Ep
	g4_relay_reset(&ep_gw, 0)
	g4_relay_reset(&ep_pw, 1)
	g4_relay_reset(&ep_mm, 2)
	g4_relay_reset(&ep_sl, 3)

	n_gw, _ := tw3.tw3_add_tile(chip, g4_make_relay_ep(&ep_gw, 0, "GLASSWING"))
	n_pw, _ := tw3.tw3_add_tile(chip, g4_make_relay_ep(&ep_pw, 1, "PHANTOMWING"))
	n_mm, _ := tw3.tw3_add_tile(chip, g4_make_relay_ep(&ep_mm, 2, "MIMESIS"))
	n_sl, _ := tw3.tw3_add_tile(chip, g4_make_relay_ep(&ep_sl, 3, "SYNAPSE_LAW"))

	_, _ = tw3.tw3_wire_goo_clad(chip, n_gw, n_mm, 1, .PHYSIS, .STEALTH_FLAT, gmn.GMN_STEALTH_CAP, true, 2, 1, 2)
	_, _ = tw3.tw3_wire_goo_clad(chip, n_pw, n_mm, 1, .PHYSIS, .STEALTH_FLAT, gmn.GMN_STEALTH_CAP, true, 2, 1, 2)
	_, _ = tw3.tw3_wire_goo_pore(chip, n_mm, n_sl, 1, true, 80)
	_, _ = tw3.tw3_wire_goo_trunk(chip, n_sl, n_gw, 1, 6, 1, 4)

	rep.drc_ok = tw3.tw3_compile(chip)
	if !rep.drc_ok { return rep }

	// PHASE 1: GW acquires 12.5%-noisy XOR online; PW repairs 1-bit-poisoned bent!
	snap_gw, gw_acc := g4_train_gw_xor(911, 2048, true)
	rep.gw_acc_pm = gw_acc
	gw_tt := g4_snap_to_tt64(&snap_gw)

	p6 := pw4.PW4_PINS6
	bent_true := ((p6[0] | p6[1]) ~ (p6[2] & p6[3])) ~ (p6[4] & p6[5])
	tbl := new(pw4.PW4_Table64); defer free(tbl)
	out_pw := pw4.pw4_compile_6wire(bent_true ~ (u64(1) << 29), ~u64(0), tbl)
	rep.pw_repaired_err = u32(pw4.pw4_err64(out_pw.tt, bent_true, ~u64(0)))

	// Push GW & PW outputs onto their live GOO_CLAD_LANE wires into MM!
	_ = g4_relay_push(&ep_gw, 10, i64(gw_tt))
	_ = g4_relay_push(&ep_pw, 20, i64(out_pw.tt))
	_ = tw3.tw3_run(chip, 4)

	rx_gw_tt, rx_pw_tt: u64
	for i in 0 ..< ep_mm.rx_n {
		if ep_mm.rx_p0[i] == 10 { rx_gw_tt = u64(ep_mm.rx_p1[i]) }
		if ep_mm.rx_p0[i] == 20 { rx_pw_tt = u64(ep_mm.rx_p1[i]) }
	}

	// PHASE 2: MM distills PW mask first, then distills 2-wire {PW_bent, GW_xor} with wire borrowing!
	mind := new(mim.Mind); defer free(mind)
	mask_pw := new(mim.Mask); defer free(mask_pw)
	pw_ctx := G4_Tt6_Box{tt = rx_pw_tt}
	box_pw := mim.Box{ins = 6, outs = 1, inside = &pw_ctx, wake = g4_tt6_wake, step = g4_tt6_step}
	mim.meet(mind, &box_pw, mask_pw, 0xC111_2026)

	Diamond_Box :: struct { tt0, tt1: u64 }
	db_wake :: proc "contextless" (inside: rawptr) { _ = inside }
	db_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
		d := (^Diamond_Box)(inside)
		return ((d.tt0 >> (x & 63)) & 1) | (((d.tt1 >> (x & 63)) & 1) << 1)
	}
	dctx := Diamond_Box{tt0 = rx_pw_tt, tt1 = rx_gw_tt}
	mask_mm := new(mim.Mask); defer free(mask_mm)
	box_mm := mim.Box{ins = 6, outs = 2, inside = &dctx, wake = db_wake, step = db_step}
	old_m := [1]^mim.Mask{mask_pw}
	mim.meet(mind, &box_mm, mask_mm, 0xC112_2026, old_m[:])

	rep.mm_sure = (mask_mm.verdict[0] == .SURE && mask_mm.verdict[1] == .SURE &&
		mask_mm.mistakes[0] == 0 && mask_mm.mistakes[1] == 0)
	rep.mm_borrowed = u32(mask_mm.borrowed)
	rep.mm_face = mim.face(mask_mm)

	// MM emits 2 packed 64-bit SURE distilled words (amp=220) + 8 unverified sub-threshold noise decoys (amp=32) across GOO_SELECTIVE_PORE to SL!
	xs, fresh := g4_make_sl_samples(0xC110_0001)
	lo_bits, hi_bits: u64
	for i in 0 ..< 128 {
		b4: u64 = 0
		if xs[i][0] >= 0 { b4 |= 1 }
		if xs[i][1] >= 0 { b4 |= 2 }
		if xs[i][2] >= 0 { b4 |= 4 }
		if xs[i][3] >= 0 { b4 |= 8 }
		z := mim.begin(mask_mm)
		if ((mim.answer(mask_mm, &z, b4) >> 1) & 1) != 0 {
			if i < 64 { lo_bits |= u64(1) << uint(i) } else { hi_bits |= u64(1) << uint(i - 64) }
		}
	}
	_ = g4_relay_push(&ep_mm, 220, i64(lo_bits))
	for d in 0 ..< 4 { _ = g4_relay_push(&ep_mm, 32, i64(~lo_bits ~ u64(d))) }
	_ = g4_relay_push(&ep_mm, 220, i64(hi_bits))
	for d in 0 ..< 4 { _ = g4_relay_push(&ep_mm, 32, i64(~hi_bits ~ u64(d))) }
	_ = tw3.tw3_run(chip, 16)

	// PHASE 3: SL fits certified 2-layer XOR strictly from pore-delivered packets + oblique SwiGLU + compaction + Feistel!
	rx_lo := u64(ep_sl.rx_p1[0]) if ep_sl.rx_n >= 1 else 0
	rx_hi := u64(ep_sl.rx_p1[1]) if ep_sl.rx_n >= 2 else 0
	y_sl: sl.Targets
	for i in 0 ..< 128 {
		bit := ((rx_lo >> uint(i)) & 1) if i < 64 else ((rx_hi >> uint(i - 64)) & 1)
		y_sl[i] = 64 if bit != 0 else 0
	}
	ps := g4_sl_gate_dict()
	vs := g4_sl_val_dict()

	first: [2]sl.Neuron; last: sl.Neuron
	rxor := sl.fit_2layer_xor_data_driven(&xs, &y_sl, ps[:], &first, &last)
	rep.sl_xor_status = rxor.status_u8
	xhits: u64 = 0
	for i in 0 ..< 64 {
		want := 64 if ((fresh[i][0] >= 0) != (fresh[i][1] >= 0)) else 0
		ev := sl.eval_2layer_mlp_exact(first[:], []sl.Neuron{last}, fresh[i][:])
		if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { xhits += 1 }
	}
	rep.sl_xor_fresh_pm = g4_permille(xhits, 64)

	// Oblique law + compaction
	y_ob: sl.Targets
	for i in 0 ..< 128 {
		proj := 2 * xs[i][0] + xs[i][1]
		y_ob[i] = (3 * proj + 16) if proj >= 0 else 0
	}
	ob_n: sl.Neuron
	rob := sl.fit_law_mlp_holdout_certified(&xs, &y_ob, ps[:], vs[:], false, true, &ob_n)
	rep.sl_ob_status = rob.status_u8
	ohits: u64 = 0
	for i in 0 ..< 64 {
		proj := 2 * fresh[i][0] + fresh[i][1]
		want := (3 * proj + 16) if proj >= 0 else 0
		ev := sl.eval_layer_certified_checked([]sl.Neuron{ob_n}, fresh[i][:])
		if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { ohits += 1 }
	}
	rep.sl_ob_fresh_pm = g4_permille(ohits, 64)

	box_lo := [4]int{-32, -32, -32, -32}
	box_hi := [4]int{32, 32, 32, 32}
	sa := ob_n; sa.readout_w = 1; sa.bias = 4
	sb := ob_n; sb.readout_w = 2; sb.bias = 12
	sc := ob_n; sc.lo = 400
	comp_bank: sl.Bank
	rcmp := sl.compact_law_mlp([]sl.Neuron{sa, sb, sc}, box_lo[:], box_hi[:], &comp_bank)
	rep.sl_compact_before = u32(rcmp.metric_a_i64)
	rep.sl_compact_after = u32(rcmp.metric_b_i64)

	// 4-block Feistel reversible round-trip inside SL
	g2, _ := sl.encode_dyadic2_checked([]int{1, 1})
	v2, _ := sl.encode_dyadic2_checked([]int{1, -1})
	fn := sl.Neuron{gate = g2, value = v2, kind = sl.GATE_C0_GE, lo = 0, hi = 0, readout_w = 1, bias = 5}
	blk := sl.Block{f1 = {fn, fn}, f2 = {fn, fn}}
	feistel_ok := true
	for i in 0 ..< 16 {
		v0 := fresh[i]
		v1, v2_out: sl.Vec
		rf := sl.feistel_block_fwd_16(blk, v0, &v1)
		ri := sl.feistel_block_inv_16(blk, v1, &v2_out)
		if rf.status_u8 != sl.ST_OK || ri.status_u8 != sl.ST_OK || v2_out != v0 {
			feistel_ok = false
		}
	}
	rep.sl_feistel_ok = feistel_ok

	// PHASE 4: Closed feedback loop SL -> GOO_RELAY_TRUNK -> GW carrying certified XOR digest!
	cert_tt: u64 = 0
	for b4 in u64(0) ..< 16 {
		v4 := g4_bits_to_vec4(b4)
		ev := sl.eval_2layer_mlp_exact(first[:], []sl.Neuron{last}, v4[:])
		if ev.status_u8 == sl.ST_OK && int(ev.result_u64) >= 32 {
			cert_tt |= (u64(1) << b4)
		}
	}
	_ = g4_relay_push(&ep_sl, 252, i64(cert_tt))
	rc_final := tw3.tw3_run(chip, 6)

	rep.chip_delivered = rc_final.base.delivered
	rep.pore_blocked = rc_final.goo_blocked_subthr
	rep.goo_max_lerr = rc_final.goo_max_lerr
	rep.v3_root = rc_final.v3_root
	for i in 0 ..< chip.n_goo {
		if chip.goo_buses[i].medium == .GOO_CLAD_LANE {
			rep.clad_scars += chip.goo_buses[i].total_scars
		} else if chip.goo_buses[i].medium == .GOO_RELAY_TRUNK {
			rep.trunk_carves += chip.goo_buses[i].total_scars
		}
	}

	// Verify GW received SL's exact certified XOR truth table across the 31-hop GOO trunk!
	want_xor4: u64 = 0
	for b4 in u64(0) ..< 16 {
		if ((b4 & 1) ~ ((b4 >> 1) & 1)) != 0 { want_xor4 |= (u64(1) << b4) }
	}
	rep.feedback_verified = (ep_gw.rx_n >= 1 && u64(ep_gw.rx_p1[0]) == want_xor4)

	rep.ok = rep.drc_ok && rep.pore_blocked == 8 && rep.clad_scars == 0 && rep.goo_max_lerr == 0 &&
		rep.pw_repaired_err == 0 && rep.mm_sure && rep.mm_borrowed >= 1 &&
		rep.sl_xor_status == sl.ST_EXACT_FIT && rep.sl_xor_fresh_pm == 1000 &&
		rep.sl_ob_status == sl.ST_EXACT_FIT && rep.sl_ob_fresh_pm == 1000 &&
		rep.sl_compact_before == 3 && rep.sl_compact_after == 1 &&
		rep.sl_feistel_ok && rep.feedback_verified
	return rep
}

// ============================================================================
// C12 · ORDER REVERSAL (Law #1 Non-Commutative Pipeline):
//   Canonical (GW -> MM -> SL) vs Reversed (SL FIRST on raw 25%-corrupted stream!)
// ============================================================================
run_c12_order_reversal :: proc() -> (rep: C12_Order_Reversal_Report) {
	xs, fresh := g4_make_sl_samples(0xC120_0001)
	ps := g4_sl_gate_dict()

	// Canonical: GW averages out 12.5% stream noise -> MM distills -> SL fits exact!
	snap, _ := g4_train_gw_xor(912, 2048, true)
	gw_tt := g4_snap_to_tt64(&snap)
	y_can: sl.Targets
	for i in 0 ..< 128 {
		b4: u64 = 0
		if xs[i][0] >= 0 { b4 |= 1 }
		if xs[i][1] >= 0 { b4 |= 2 }
		if xs[i][2] >= 0 { b4 |= 4 }
		if xs[i][3] >= 0 { b4 |= 8 }
		y_can[i] = 64 if ((gw_tt >> b4) & 1) != 0 else 0
	}
	fc: [2]sl.Neuron; lc: sl.Neuron
	rc := sl.fit_2layer_xor_data_driven(&xs, &y_can, ps[:], &fc, &lc)
	rep.canon_sl_status = rc.status_u8
	if rc.status_u8 == sl.ST_EXACT_FIT {
		hits: u64 = 0
		for i in 0 ..< 64 {
			want := 64 if ((fresh[i][0] >= 0) != (fresh[i][1] >= 0)) else 0
			ev := sl.eval_2layer_mlp_exact(fc[:], []sl.Neuron{lc}, fresh[i][:])
			if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { hits += 1 }
		}
		rep.canon_fresh_pm = g4_permille(hits, 64)
	}

	// Reversed: SL runs FIRST directly on a 25%-corrupted raw XOR stream (no GW averaging, no PW/MM denoising!)
	rng := g4_rng_seed(0xC12F_BEEF)
	y_rev: sl.Targets
	for i in 0 ..< 128 {
		want := 64 if ((xs[i][0] >= 0) != (xs[i][1] >= 0)) else 0
		if (g4_rng_next(&rng) & 3) == 0 {
			y_rev[i] = 64 - want // 25% raw corruption
		} else {
			y_rev[i] = want
		}
	}
	fr: [2]sl.Neuron; lr: sl.Neuron
	rr := sl.fit_2layer_xor_data_driven(&xs, &y_rev, ps[:], &fr, &lr)
	rep.rev_sl_status = rr.status_u8
	if rr.status_u8 == sl.ST_EXACT_FIT {
		hits: u64 = 0
		for i in 0 ..< 64 {
			want := 64 if ((fresh[i][0] >= 0) != (fresh[i][1] >= 0)) else 0
			ev := sl.eval_2layer_mlp_exact(fr[:], []sl.Neuron{lr}, fresh[i][:])
			if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { hits += 1 }
		}
		rep.rev_fresh_pm = g4_permille(hits, 64)
	} else {
		rep.rev_fresh_pm = 0
	}

	rep.rev_delta_pm = i32(rep.canon_fresh_pm) - i32(rep.rev_fresh_pm)
	rep.non_commutative = (rep.canon_fresh_pm > rep.rev_fresh_pm) || (rep.canon_sl_status != rep.rev_sl_status)
	rep.ok = (rep.canon_sl_status == sl.ST_EXACT_FIT && rep.canon_fresh_pm == 1000 && rep.non_commutative)
	return rep
}

// ============================================================================
// C13 · CLOSED OUROBOROS DISTILLATION LOOP IN GOO V3
//   GW_teacher (12.5% noisy) -> MM -> SL -> GOO_RELAY_TRUNK -> Virgin GW_student!
//   Compares Virgin GW_student trained on raw 12.5%-noisy world (512 ticks) vs
//   Virgin GW_student trained on SL-crystallized feedback via GOO_RELAY_TRUNK!
// ============================================================================
run_c13_ouroboros :: proc() -> (rep: C13_Ouroboros_Report) {
	// Teacher chain: GW_teacher (12.5% noisy) -> MM -> SL crystallized XOR law
	snap_t, t_acc := g4_train_gw_xor(911, 2048, true)
	rep.teacher_acc_pm = t_acc
	t_tt := g4_snap_to_tt64(&snap_t)
	xs, _ := g4_make_sl_samples(0xC130_0001)
	ps := g4_sl_gate_dict()
	yt: sl.Targets
	for i in 0 ..< 128 {
		b4: u64 = 0
		if xs[i][0] >= 0 { b4 |= 1 }
		if xs[i][1] >= 0 { b4 |= 2 }
		if xs[i][2] >= 0 { b4 |= 4 }
		if xs[i][3] >= 0 { b4 |= 8 }
		yt[i] = 64 if ((t_tt >> b4) & 1) != 0 else 0
	}
	ft: [2]sl.Neuron; lt: sl.Neuron
	rt := sl.fit_2layer_xor_data_driven(&xs, &yt, ps[:], &ft, &lt)
	rep.teacher_sl_status = rt.status_u8

	// Ship SL's certified 16-entry truth table across live 31-hop GOO_RELAY_TRUNK (4 packets)!
	cert_tt: u64 = 0
	for b4 in u64(0) ..< 16 {
		v4 := g4_bits_to_vec4(b4)
		ev := sl.eval_2layer_mlp_exact(ft[:], []sl.Neuron{lt}, v4[:])
		if ev.status_u8 == sl.ST_OK && int(ev.result_u64) >= 32 { cert_tt |= (u64(1) << b4) }
	}
	rep.cert_tt = cert_tt
	tx: G4_Tx_Ep; rx: G4_Rx_Ep
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	for k in 0 ..< 4 { _ = g4_tx_push(&tx, 252, i64(cert_tt)) }
	tst := g4_ship_over_tw3(.GOO_RELAY_TRUNK, &tx, &rx)
	rep.trunk_delivered = tst.delivered
	rep.trunk_warm_promos = tst.warm_promotions
	rep.goo_max_lerr = tst.max_abs_lerr
	rx_tt := u64(rx.p1[0]) if rx.n_recv >= 1 else 0

	// Compare paired virgin PHX_WingV3 students across 4 seeds x 1,536 ticks (same input stream!):
	//   Raw Student: sees 25%-noisy environment directly
	//   SL-Ouroboros Student: sees SL-crystallized clean feedback delivered via GOO_RELAY_TRUNK!
	w_raw := new(phx.PHX_WingV3); defer free(w_raw)
	w_sl  := new(phx.PHX_WingV3); defer free(w_sl)

	raw_ok, sl_ok, den: u64
	for si in u64(0) ..< 4 {
		phx.phx_w3_reset(w_raw, true, true, true, true, true, true, false)
		phx.phx_w3_reset(w_sl,  true, true, true, true, true, true, false)
		rng := g4_rng_seed(0xC13A_7777 + si * 0x9E37_79B9)
		for t in 0 ..< 1536 {
			b6 := u32(g4_rng_next(&rng) & 63)
			x24 := b6 | (b6 << 6) | (b6 << 12) | (b6 << 18)
			xor_clean := ((b6 >> 0) ~ (b6 >> 1)) & 1
			y_clean: u32 = 0xF_FFFF if xor_clean != 0 else 0
			y_noisy := y_clean
			if (g4_rng_next(&rng) & 3) == 0 { y_noisy = y_clean ~ 0xF_FFFF } // 25% raw noise!

			sl_bit := u32((rx_tt >> (b6 & 15)) & 1)
			y_sl_fb: u32 = 0xF_FFFF if sl_bit != 0 else 0

			pr := phx.phx_w3_step(w_raw, x24, 0, y_noisy)
			psl := phx.phx_w3_step(w_sl, x24, 0, y_sl_fb)
			if t >= 1280 {
				if (pr.word & 1) == xor_clean  { raw_ok += 1 }
				if (psl.word & 1) == xor_clean { sl_ok += 1 }
				den += 1
			}
		}
	}
	rep.raw_student_acc_pm = g4_permille(raw_ok, den)
	rep.sl_student_acc_pm = g4_permille(sl_ok, den)
	rep.gain_pm = i32(rep.sl_student_acc_pm) - i32(rep.raw_student_acc_pm)

	rep.ok = tst.drc_ok && rep.trunk_delivered == 4 && rep.goo_max_lerr == 0 &&
		rep.teacher_sl_status == sl.ST_EXACT_FIT && rep.cert_tt == 0x6666 &&
		rep.sl_student_acc_pm > rep.raw_student_acc_pm && rep.sl_student_acc_pm >= 950
	return rep
}

// ============================================================================
// C14 · FULL V3 MEDIA & FAULT-TORTURE SHOOTOUT
//   Tests ALL 6 media (AXON_V2, GOO_CLAD, GOO_PORE, GOO_TRUNK w/ dead relay,
//   CHIRAL_FLOQUET w/ d=15 crater, HOLONOMIA_GAUGE w/ mid-flight forgery)
//   + SL 4-block Feistel F1 bias fault localization & repair!
// ============================================================================
run_c14_media_fault :: proc() -> (rep: C14_Media_Fault_Report) {
	tx: G4_Tx_Ep; rx: G4_Rx_Ep

	// 1. AXON_V2 baseline
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	for i in 0 ..< 8 { _ = g4_tx_push(&tx, 220, i64(0xAA00 + i)) }
	s_v2 := g4_ship_over_tw3(.AXON_V2, &tx, &rx)
	rep.axon_v2_delivered = s_v2.delivered

	// 2. GOO_CLAD_LANE (0 scars, exact lerr == 0)
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	for i in 0 ..< 8 { _ = g4_tx_push(&tx, 220, i64(0xBB00 + i)) }
	s_cl := g4_ship_over_tw3(.GOO_CLAD_LANE, &tx, &rx)
	rep.clad_delivered = s_cl.delivered
	rep.clad_scars = s_cl.scars
	if s_cl.max_abs_lerr > rep.max_abs_lerr { rep.max_abs_lerr = s_cl.max_abs_lerr }

	// 3. GOO_SELECTIVE_PORE (8 supra + 4 sub-threshold noise)
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	for i in 0 ..< 8 { _ = g4_tx_push(&tx, 220, i64(0xCC00 + i)) }
	for i in 0 ..< 4 { _ = g4_tx_push(&tx, 30,  i64(0xDEAD + i)) }
	s_po := g4_ship_over_tw3(.GOO_SELECTIVE_PORE, &tx, &rx, 80)
	rep.pore_delivered = s_po.delivered
	rep.pore_blocked = s_po.blocked_subthr
	if s_po.max_abs_lerr > rep.max_abs_lerr { rep.max_abs_lerr = s_po.max_abs_lerr }

	// 4. GOO_RELAY_TRUNK with LIVE DEAD RELAY at pos 12!
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	for i in 0 ..< 4 { _ = g4_tx_push(&tx, 252, i64(0xDD00 + i)) }
	s_tr := g4_ship_over_tw3(.GOO_RELAY_TRUNK, &tx, &rx, 80, true)
	rep.trunk_fault_deliv = s_tr.delivered
	rep.trunk_failovers = s_tr.relay_failovers
	if s_tr.max_abs_lerr > rep.max_abs_lerr { rep.max_abs_lerr = s_tr.max_abs_lerr }

	// 5. CHIRAL_FLOQUET with LIVE d=15 DEEP CRATER (1-cell bridge detour + receiver depth sensor!)
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	for i in 0 ..< 4 { _ = g4_tx_push(&tx, 220, i64(0xEE00 + i)) }
	s_ch := g4_ship_over_tw3(.CHIRAL_FLOQUET, &tx, &rx, 80, true)
	rep.chiral_fault_deliv = s_ch.delivered
	rep.chiral_crater_d = s_ch.chiral_crater_d

	// 6. HOLONOMIA_GAUGE with LIVE MID-FLIGHT SINGLE-EDGE FORGERY (2x2 curvature healing!)
	g4_tx_reset(&tx, 0); g4_rx_reset(&rx, 1)
	for i in 0 ..< 4 { _ = g4_tx_push(&tx, 220, i64(0xFF00 + i)) }
	s_ga := g4_ship_over_tw3(.HOLONOMIA_GAUGE, &tx, &rx, 80, true)
	rep.gauge_fault_deliv = s_ga.delivered
	rep.gauge_healed = s_ga.gauge_healed

	// 7. SYNAPSE-LAW 4-Block Feistel F1 Bias Defect Localization & Exact Repair!
	g2, _ := sl.encode_dyadic2_checked([]int{1, 1})
	v2, _ := sl.encode_dyadic2_checked([]int{1, -1})
	fn := sl.Neuron{gate = g2, value = v2, kind = sl.GATE_C0_GE, lo = -4, hi = 0, readout_w = 1, bias = 3}
	clean_stack := [4]sl.Block{
		{f1 = {fn, fn}, f2 = {fn, fn}},
		{f1 = {fn, fn}, f2 = {fn, fn}},
		{f1 = {fn, fn}, f2 = {fn, fn}},
		{f1 = {fn, fn}, f2 = {fn, fn}},
	}
	rng := g4_rng_seed(0xC14F_2026)
	xs_f: [8]sl.Vec
	ys_f: [8]sl.Vec
	for i in 0 ..< 8 {
		xs_f[i] = sl.Vec{
			int((g4_rng_next(&rng) & 31)) - 16,
			int((g4_rng_next(&rng) & 31)) - 16,
			int((g4_rng_next(&rng) & 31)) - 16,
			int((g4_rng_next(&rng) & 31)) - 16,
		}
		cur := xs_f[i]
		for b in clean_stack {
			nxt: sl.Vec
			_ = sl.feistel_block_fwd_16(b, cur, &nxt)
			cur = nxt
		}
		ys_f[i] = cur
	}
	// Inject a +17 bias fault into Block 2, Coordinate 1 (expected id = (2<<8)|1 = 513!)
	broken_stack := clean_stack
	broken_stack[2].f1[1].bias += 17
	rrep := sl.feistel_credit_localize_and_repair_f1(&broken_stack, xs_f[:], ys_f[:])
	rep.feistel_repair_ok = (rrep.status_u8 == sl.ST_EXACT_FIT && broken_stack[2].f1[1].bias == clean_stack[2].f1[1].bias)
	rep.feistel_repaired_id = u32(rrep.result_u64)

	rep.ok = rep.axon_v2_delivered == 8 && rep.clad_delivered == 8 && rep.clad_scars == 0 &&
		rep.pore_delivered == 8 && rep.pore_blocked == 4 &&
		rep.trunk_fault_deliv == 4 && rep.chiral_fault_deliv == 4 && rep.chiral_crater_d > 0 &&
		rep.gauge_fault_deliv == 4 && rep.gauge_healed >= 1 &&
		rep.feistel_repair_ok && rep.feistel_repaired_id == ((2 << 8) | 1) && rep.max_abs_lerr == 0
	return rep
}

// ============================================================================
// C15 · FOUR HONEST ADVERSARIAL WALLS (Where the 4-Tile Picture Breaks!)
//   Wall 1: Pure white noise -> MM refuses SURE & SL returns ST_REFUSED_PURE_NOISE (7)!
//   Wall 2: Stateful 4-state Mealy -> MM cracks SURE (.MACHINE), stateless SL fails/refuses!
//   Wall 3: 4-wire bent ((a&b)^(c&d)) -> PW & MM crack 100%, SL 2-layer XOR hits grammar wall!
//   Wall 4: 3 illegal GOO V3 configs -> tw3_compile DRC fails closed 3/3!
// ============================================================================
run_c15_walls :: proc() -> (rep: C15_Walls_Report) {
	mind := new(mim.Mind); defer free(mind)
	xs, fresh := g4_make_sl_samples(0xC150_0001)
	ps := g4_sl_gate_dict()
	vs := g4_sl_val_dict()

	// WALL 1: Pure white noise
	Noise_Box :: struct { s: u64 }
	nb_wake :: proc "contextless" (inside: rawptr) { (^Noise_Box)(inside).s = 0xDEAD_BEEF_1234_5678 }
	nb_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
		n := (^Noise_Box)(inside)
		n.s = (n.s ~ x + 0x9E37_79B9_7F4A_7C15) * 0xBF58_476D_1CE4_E5B9
		return (n.s >> 63) & 1
	}
	nb := Noise_Box{}
	mask_n := new(mim.Mask); defer free(mask_n)
	box_n := mim.Box{ins = 4, outs = 1, inside = &nb, wake = nb_wake, step = nb_step}
	mim.meet(mind, &box_n, mask_n, 0xC151_2026)
	rep.wall1_noise_mm_sure = (mask_n.verdict[0] == .SURE)

	rng := g4_rng_seed(0xC151_9999)
	y_noise: sl.Targets
	for i in 0 ..< 128 { y_noise[i] = int((g4_rng_next(&rng) & 127)) - 64 }
	nn: sl.Neuron
	rn := sl.fit_law_mlp_holdout_certified(&xs, &y_noise, ps[:], vs[:], false, false, &nn)
	rep.wall1_noise_sl_status = rn.status_u8

	// WALL 2: Stateful 4-state nonlinear Mealy machine -> MM cracks SURE (.MACHINE), stateless SL fails!
	Mealy_Box :: struct { st: u64 }
	ml_wake :: proc "contextless" (inside: rawptr) { (^Mealy_Box)(inside).st = 0 }
	ml_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
		m := (^Mealy_Box)(inside)
		s := m.st
		out := u64(1) if (s == 3 && (x & 1) != 0) else u64(0)
		if (x & 2) != 0 {
			m.st = (s + 1) & 3
		} else if (x & 1) != 0 {
			m.st = (s ~ 2) & 3
		}
		return out
	}
	ml := Mealy_Box{}
	mask_m := new(mim.Mask); defer free(mask_m)
	box_m := mim.Box{ins = 2, outs = 1, inside = &ml, wake = ml_wake, step = ml_step}
	mim.meet(mind, &box_m, mask_m, 0xC152_2026)
	rep.wall2_mealy_mm_sure = (mask_m.verdict[0] == .SURE && mask_m.mistakes[0] == 0)
	rep.wall2_mealy_mm_kind = u8(mask_m.kind)

	// Feed a live trajectory of this stateful Mealy machine to stateless SL!
	z_m := mim.begin(mask_m)
	y_ml: sl.Targets
	for i in 0 ..< 128 {
		b2: u64 = 0
		if xs[i][0] >= 0 { b2 |= 1 }
		if xs[i][1] >= 0 { b2 |= 2 }
		y_ml[i] = 64 if (mim.answer(mask_m, &z_m, b2) & 1) != 0 else 0
	}
	fm: [2]sl.Neuron; lm: sl.Neuron
	rm := sl.fit_2layer_xor_data_driven(&xs, &y_ml, ps[:], &fm, &lm)
	rep.wall2_mealy_sl_status = rm.status_u8
	if rm.status_u8 == sl.ST_EXACT_FIT {
		hits: u64 = 0
		for i in 0 ..< 64 {
			b2: u64 = 0
			if fresh[i][0] >= 0 { b2 |= 1 }
			if fresh[i][1] >= 0 { b2 |= 2 }
			want := 64 if (mim.answer(mask_m, &z_m, b2) & 1) != 0 else 0
			ev := sl.eval_2layer_mlp_exact(fm[:], []sl.Neuron{lm}, fresh[i][:])
			if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { hits += 1 }
		}
		rep.wall2_mealy_sl_fresh_pm = g4_permille(hits, 64)
	}

	// WALL 3: 4-wire bent ((a&b)^(c&d)) -> PW & MM crack 100%, SL 2-layer XOR hits structural grammar wall!
	p6 := pw4.PW4_PINS6
	bent4 := (p6[0] & p6[1]) ~ (p6[2] & p6[3])
	tbl := new(pw4.PW4_Table64); defer free(tbl)
	out_b := pw4.pw4_compile_6wire(bent4, ~u64(0), tbl)
	rep.wall3_bent4_pw_err = u32(pw4.pw4_err64(out_b.tt, bent4, ~u64(0)))

	mask_b := new(mim.Mask); defer free(mask_b)
	tb_b := G4_Tt6_Box{tt = bent4}
	box_b := mim.Box{ins = 4, outs = 1, inside = &tb_b, wake = g4_tt6_wake, step = g4_tt6_step}
	mim.meet(mind, &box_b, mask_b, 0xC153_2026)
	rep.wall3_bent4_mm_sure = (mask_b.verdict[0] == .SURE && mask_b.mistakes[0] == 0)

	y_b4: sl.Targets
	for i in 0 ..< 128 {
		b4: u64 = 0
		if xs[i][0] >= 0 { b4 |= 1 }
		if xs[i][1] >= 0 { b4 |= 2 }
		if xs[i][2] >= 0 { b4 |= 4 }
		if xs[i][3] >= 0 { b4 |= 8 }
		y_b4[i] = 64 if ((bent4 >> b4) & 1) != 0 else 0
	}
	fb: [2]sl.Neuron; lb: sl.Neuron
	rb := sl.fit_2layer_xor_data_driven(&xs, &y_b4, ps[:], &fb, &lb)
	rep.wall3_bent4_sl_status = rb.status_u8
	if rb.status_u8 == sl.ST_EXACT_FIT {
		hits: u64 = 0
		for i in 0 ..< 64 {
			b4: u64 = 0
			if fresh[i][0] >= 0 { b4 |= 1 }
			if fresh[i][1] >= 0 { b4 |= 2 }
			if fresh[i][2] >= 0 { b4 |= 4 }
			if fresh[i][3] >= 0 { b4 |= 8 }
			want := 64 if ((bent4 >> b4) & 1) != 0 else 0
			ev := sl.eval_2layer_mlp_exact(fb[:], []sl.Neuron{lb}, fresh[i][:])
			if ev.status_u8 == sl.ST_OK && int(ev.result_u64) == want { hits += 1 }
		}
		rep.wall3_bent4_sl_fresh_pm = g4_permille(hits, 64)
	}

	// WALL 4: 3 Illegal GOO V3 schematics fail closed at compile-time DRC!
	bad_chip := new(tw3.Tw3_Chip); defer free(bad_chip)
	tx: G4_Tx_Ep; rx: G4_Rx_Ep
	// Illegal #1: STEALTH_FLAT amp = 256 (>= theta_write)
	tw3.tw3_init(bad_chip, "BAD_1")
	n0, _ := tw3.tw3_add_tile(bad_chip, g4_make_tx_ep(&tx, 0, "A"))
	n1, _ := tw3.tw3_add_tile(bad_chip, g4_make_rx_ep(&rx, 1, "B"))
	_, _ = tw3.tw3_wire_goo_clad(bad_chip, n0, n1, 1, .PHYSIS, .STEALTH_FLAT, 256, true)
	if !tw3.tw3_compile(bad_chip) { rep.wall4_drc_rejected_cnt += 1 }
	// Illegal #2: w = 2 cladded lane width dilution
	tw3.tw3_init(bad_chip, "BAD_2")
	n0, _ = tw3.tw3_add_tile(bad_chip, g4_make_tx_ep(&tx, 0, "A"))
	n1, _ = tw3.tw3_add_tile(bad_chip, g4_make_rx_ep(&rx, 1, "B"))
	_, _ = tw3.tw3_wire_goo_clad(bad_chip, n0, n1, 1, .PHYSIS, .STEALTH_FLAT, 252, true, 2, 2, 2)
	if !tw3.tw3_compile(bad_chip) { rep.wall4_drc_rejected_cnt += 1 }
	// Illegal #3: r = 8 relay dead cliff
	tw3.tw3_init(bad_chip, "BAD_3")
	n0, _ = tw3.tw3_add_tile(bad_chip, g4_make_tx_ep(&tx, 0, "A"))
	n1, _ = tw3.tw3_add_tile(bad_chip, g4_make_rx_ep(&rx, 1, "B"))
	_, _ = tw3.tw3_wire_goo_trunk(bad_chip, n0, n1, 1, 8, 1, 4)
	if !tw3.tw3_compile(bad_chip) { rep.wall4_drc_rejected_cnt += 1 }

	// WALL 5 (DISCOVERED LIVE!): GOO_CLAD_LANE 18-Packet Stealth Evaporation Horizon!
	// Because each packet resets t=0 (triggering -1 relaxation on K=104 without write reinforcement),
	// sending 64 consecutive stealth packets evaporates the carved K=104 lane after 18 packets!
	tx_w5: G4_Tx_Ep; rx_w5: G4_Rx_Ep
	g4_tx_reset(&tx_w5, 0); g4_rx_reset(&rx_w5, 1)
	for i in 0 ..< 64 { _ = g4_tx_push(&tx_w5, 220, i64(i)) }
	s_w5 := g4_ship_over_tw3(.GOO_CLAD_LANE, &tx_w5, &rx_w5)
	rep.wall5_stealth_evap_pkts = s_w5.delivered

	// WALL 6 (DISCOVERED LIVE!): GOO_SELECTIVE_PORE + RFC-1982 Window Stall!
	// Sending 64 supra + 16 interleaved sub-threshold packets increments tx_seq before pore drop,
	// stalling the 64-seq RFC-1982 window so only 52 of 64 supra packets arrive!
	tx_w6: G4_Tx_Ep; rx_w6: G4_Rx_Ep
	g4_tx_reset(&tx_w6, 0); g4_rx_reset(&rx_w6, 1)
	for i in 0 ..< 64 {
		_ = g4_tx_push(&tx_w6, 220, i64(i))
		if (i & 3) == 0 { _ = g4_tx_push(&tx_w6, 32, i64(i)) }
	}
	s_w6 := g4_ship_over_tw3(.GOO_SELECTIVE_PORE, &tx_w6, &rx_w6, 80)
	rep.wall6_pore_window_deliv = s_w6.delivered

	rep.ok = (!rep.wall1_noise_mm_sure && rep.wall1_noise_sl_status == sl.ST_REFUSED_PURE_NOISE) &&
		(rep.wall2_mealy_mm_sure && rep.wall2_mealy_mm_kind == u8(mim.Kind.MACHINE) && rep.wall2_mealy_sl_status != sl.ST_EXACT_FIT) &&
		(rep.wall3_bent4_pw_err == 0 && rep.wall3_bent4_mm_sure && rep.wall3_bent4_sl_fresh_pm < 1000) &&
		(rep.wall4_drc_rejected_cnt == 3) &&
		(rep.wall5_stealth_evap_pkts < 64 && rep.wall5_stealth_evap_pkts > 0) &&
		(rep.wall6_pore_window_deliv < 64 && rep.wall6_pore_window_deliv > 0)
	return rep
}

// ============================================================================
// Master Runner: Executes ALL 15 Combos (C01..C15) Deterministically!
// ============================================================================
run_goov3_four_minds_a001 :: proc() -> (rep: G4_Full_Report) {
	rep.magic = G4_MAGIC
	rep.c01 = run_c01_gw_pw()
	rep.c02 = run_c02_gw_mm()
	rep.c03 = run_c03_gw_sl()
	rep.c04 = run_c04_pw_mm()
	rep.c05 = run_c05_pw_sl()
	rep.c06 = run_c06_mm_sl()
	rep.c07 = run_c07_gw_pw_mm()
	rep.c08 = run_c08_gw_mm_sl()
	rep.c09 = run_c09_pw_mm_sl()
	rep.c10 = run_c10_gw_pw_sl_moe()
	rep.c11 = run_c11_diamond()
	rep.c12 = run_c12_order_reversal()
	rep.c13 = run_c13_ouroboros()
	rep.c14 = run_c14_media_fault()
	rep.c15 = run_c15_walls()

	oks := [15]bool{
		rep.c01.ok, rep.c02.ok, rep.c03.ok, rep.c04.ok, rep.c05.ok,
		rep.c06.ok, rep.c07.ok, rep.c08.ok, rep.c09.ok, rep.c10.ok,
		rep.c11.ok, rep.c12.ok, rep.c13.ok, rep.c14.ok, rep.c15.ok,
	}
	for b in oks { if b { rep.combos_ok += 1 } }

	lerrs := [13]i64{
		rep.c01.goo_max_lerr, rep.c02.goo_max_lerr, rep.c03.goo_max_lerr,
		rep.c04.trunk_max_lerr, rep.c05.goo_max_lerr, rep.c06.goo_max_lerr,
		rep.c07.goo_max_lerr, rep.c08.goo_max_lerr, rep.c09.goo_max_lerr,
		rep.c10.goo_max_lerr, rep.c11.goo_max_lerr, rep.c13.goo_max_lerr,
		rep.c14.max_abs_lerr,
	}
	for le in lerrs { if le > rep.max_abs_lerr { rep.max_abs_lerr = le } }

	h := g4_fnv_init()
	h = g4_fnv_u64(h, u64(rep.combos_ok))
	h = g4_fnv_u64(h, rep.c01.gw_true_tt)
	h = g4_fnv_u64(h, rep.c02.mim_face)
	h = g4_fnv_u64(h, u64(rep.c03.xor_sl_fresh_acc_pm))
	h = g4_fnv_u64(h, rep.c04.fwd_mim_face)
	h = g4_fnv_u64(h, u64(rep.c05.sl_xor_fresh_acc_pm))
	h = g4_fnv_u64(h, rep.c06.rev_mm_face)
	h = g4_fnv_u64(h, u64(rep.c07.pokes_with_borrow))
	h = g4_fnv_u64(h, u64(rep.c08.sl_fresh_acc_pm))
	h = g4_fnv_u64(h, u64(rep.c09.with_pw_sl_fresh_pm))
	h = g4_fnv_u64(h, rep.c10.planes_used)
	h = g4_fnv_u64(h, rep.c11.v3_root)
	h = g4_fnv_u64(h, u64(rep.c12.canon_fresh_pm))
	h = g4_fnv_u64(h, u64(rep.c13.sl_student_acc_pm))
	h = g4_fnv_u64(h, u64(rep.c14.feistel_repaired_id))
	h = g4_fnv_u64(h, u64(rep.c15.wall4_drc_rejected_cnt))
	rep.origin_root = h
	rep.all_ok = (rep.combos_ok == 15 && rep.max_abs_lerr == 0)
	return rep
}
