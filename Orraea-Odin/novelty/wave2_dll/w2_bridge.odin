package novelty_wave2_eyes

import "base:runtime"
import "core:math"
import bc "root:orraea-eyes/bionic_chronos_ocellus/src"
import bcv2 "root:orraea-eyes/bionic_chronos_ocellus/v2"
import cw "root:orraea-eyes/copy_wheel_ocellus/src"
import cwv2 "root:orraea-eyes/copy_wheel_ocellus/v2"
import bm "root:orraea-eyes/bionic_metasurface_ocellus/src"
import bmv2 "root:orraea-eyes/bionic_metasurface_ocellus/v2"
import qm "root:orraea-eyes/quantum_mind_ocellus/src"
import qmv2 "root:orraea-eyes/quantum_mind_ocellus/v2"
import abi2 "root:orraea-eyes/ocellus_abi_v2"
import wcbwa "root:orraea-eyes/wave2_bedrock/cbwa-v2/src"

// ============================================================================
// NOVELTY-CHASSIS-a001 Wave-2 Ocelli DLL Bridge (Slots 7..10)
// Matches W2_Eye_Output_64 in novelty/src/nov_types.odin byte-for-byte.
// Zero `do` across the entire file.
// ============================================================================

BOUND_KIND_INTEGER_EXACT    :: u8(0)
BOUND_KIND_FLOAT64_INTERVAL :: u8(1)
BOUND_KIND_REFUSED_CLOSED   :: u8(2)

W2_Out_64 :: struct #align(64) {
	ocellus_kind:  u8,
	belnap:        u8,
	identity:      u8,
	bound_kind:    u8,
	accepted:      u8,
	refused_ok:    u8,
	verdict_code:  u8,
	flags:         u8,
	observed_b:    u32,
	probe_cost:    u32,
	witness_hash:  u64,
	bound_lo_bits: u64,
	bound_hi_bits: u64,
	metric_a:      i64,
	metric_b:      i64,
	metric_c:      i64,
}
#assert(size_of(W2_Out_64) == 64)
#assert(align_of(W2_Out_64) == 64)

@(private="file")
w2_rng_u64 :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	s^ = x
	return x * 0x2545_F491_4F6C_DD1D
}

// ── Slot 7: Bionic Chronos (RSTDP_Reflex + Looming TTC + emit_chronos_receipt) ──
@(export)
w2_chronos_probe :: proc "c" (input_tag: u64, alt_flag: u8, corrupt_flag: u8, out: ^W2_Out_64) -> u8 {
	if out == nil {
		return 0
	}
	out^ = {}

	// Real v2 Organ II: pure-integer LIF + 3-factor R-STDP directional reflex
	rf: bcv2.RSTDP_Reflex
	bcv2.rstdp_init(&rf)
	in_dir := u8(0) if alt_flag == 0 else u8(1)
	rew := i16(1) if alt_flag == 0 else i16(-1)
	for _ in 0 ..< 8 {
		_ = bcv2.rstdp_step(&rf, in_dir, rew)
	}

	// Real src looming box evaluation (distinct expansion rate on alt_flag)
	b1 := bc.Quad_Box{t = 10, left = -20, right = 20, top = -20, bottom = 20}
	b2 := bc.Quad_Box{t = 20, left = -25, right = 25, top = -25, bottom = 25}
	if alt_flag != 0 {
		b2 = bc.Quad_Box{t = 20, left = -30, right = 30, top = -30, bottom = 30}
	}
	m_loom := bc.looming_eval_boxes(b1, b2)

	// Causal availability firewall (corrupt_flag != 0 triggers stale epoch refusal)
	root := (u64(0xBC07) ~ input_tag) | u64(1)
	causal := abi2.Causal_Stamp{source_epoch = 7, available_epoch = 7, origin_root = root}
	if corrupt_flag != 0 {
		causal = abi2.Causal_Stamp{source_epoch = 99, available_epoch = 7, origin_root = root}
	}
	action := abi2.Probe_Action{probe_cost = 4, is_perturbing = false, consult_region_r = 0x03}
	rec, ok := bc.emit_chronos_receipt(1, 2, &m_loom, causal, action)

	obs_b := u32(size_of(rf) + size_of(b1) * 2 + size_of(m_loom) + size_of(rec))
	out.ocellus_kind = u8(rec.ocellus)
	out.belnap = u8(rec.belnap)
	out.identity = u8(rec.identity)
	out.verdict_code = m_loom.motion_kind
	out.flags = u8(rec.flags & 0xFF)
	out.observed_b = obs_b
	out.probe_cost = rec.probe_cost
	out.witness_hash = rec.origin_and_witness

	if ok {
		ttc_i := i64(m_loom.ttc_ticks)
		out.bound_kind = BOUND_KIND_INTEGER_EXACT
		out.accepted = 1
		out.refused_ok = 0
		out.bound_lo_bits = u64(ttc_i)
		out.bound_hi_bits = u64(ttc_i)
		out.metric_a = ttc_i
		out.metric_b = i64(rf.w[0][0])
		out.metric_c = i64(rf.w[1][1])
		return 1
	}

	out.bound_kind = BOUND_KIND_REFUSED_CLOSED
	out.accepted = 0
	out.refused_ok = 1 if (rec.identity == .Refused_Fail_Closed && rec.ocellus == .Bionic_Chronos) else 0
	out.metric_a = i64(m_loom.ttc_ticks)
	out.metric_b = i64(rf.w[0][0])
	out.metric_c = i64(rf.w[1][1])
	return 0
}

// ── Slot 8: Bionic Penumbra (CRT-BM + Minimax Feint DP + emit_copy_wheel_receipt) ──
@(export)
w2_penumbra_probe :: proc "c" (input_tag: u64, alt_flag: u8, corrupt_flag: u8, out: ^W2_Out_64) -> u8 {
	if out == nil {
		return 0
	}
	context = runtime.default_context()
	out^ = {}

	// Real src: CRT-BM rational recurrence theft (deg-6 denom=2 vs deg-3 denom=7)
	rp: cw.Crt_Rational_Result
	seq_bytes: u32 = 0
	if alt_flag == 0 {
		price: [20]i128
		c4 := [4]i128{1, 0, -1, 0}
		s4 := [4]i128{0, 1, 0, -1}
		for i in 0 ..< 20 {
			alt: i128 = 1 if (i % 2 == 0) else -1
			price[i] = 50_000 + 7 * i128(i) + 120 * alt + 300 * c4[i % 4] + 200 * s4[i % 4] + (i128(1) << uint(20 - i))
		}
		rp = cw.steal_rational_crt_bm(price[:16], 8, 4)
		seq_bytes = u32(size_of(price))
	} else {
		p7: i128 = 1
		for _ in 0 ..< 15 {
			p7 *= 7
		}
		s7: [16]i128
		s7[0] = p7
		s7[1] = 2 * p7
		s7[2] = 5 * p7
		for i := 3; i < 16; i += 1 {
			s7[i] = (3 * s7[i - 1] - s7[i - 2] + 5 * s7[i - 3]) / 7
		}
		rp = cw.steal_rational_crt_bm(s7[:12], 8, 4)
		seq_bytes = u32(size_of(s7))
	}

	// Real v2 Organ IV: 2-Player Minimax Feint-Budget DP (feints=0 vs feints=1)
	thief := cw.make_piton_thief_mealy()
	feint_budget := int(0) if alt_flag == 0 else int(1)
	mm, mm_ok := cwv2.solve_minimax_feint_dp(&thief, 12, feint_budget, cw.fang_piton_reward)

	root := (u64(0xAA08) ~ input_tag) | u64(1)
	causal := abi2.Causal_Stamp{source_epoch = 4, available_epoch = 4, origin_root = root}
	action := abi2.Probe_Action{probe_cost = 9, is_perturbing = false, consult_region_r = 0x0F}

	rec: abi2.Ocellus_Receipt
	ok: bool
	if corrupt_flag != 0 {
		// Trigger real +Inf fail-closed refusal via ocellus_abi_v2 pair tie check
		rec, ok = cw.emit_copy_wheel_pair_tie_check(1, math.inf_f64(1), 2, 1.0, causal, 0, action)
	} else {
		rec, ok = cw.emit_copy_wheel_receipt(1, 2, rp.verdict, rp.degree, 4, causal, action)
	}

	obs_b := seq_bytes + u32(size_of(thief) + size_of(rp) + size_of(mm) + size_of(rec))
	out.ocellus_kind = u8(rec.ocellus)
	out.belnap = u8(rec.belnap)
	out.identity = u8(rec.identity)
	out.verdict_code = u8(rp.verdict)
	out.flags = u8(rec.flags & 0xFF)
	out.observed_b = obs_b
	out.probe_cost = rec.probe_cost
	out.witness_hash = rec.origin_and_witness
	out.metric_a = mm.opt_val if mm_ok else i64(-1)
	out.metric_b = i64(rp.degree)
	out.metric_c = i64(rp.denom)

	if ok && mm_ok {
		out.bound_kind = BOUND_KIND_FLOAT64_INTERVAL
		out.accepted = 1
		out.refused_ok = 0
		out.bound_lo_bits = transmute(u64)rec.bound_lo
		out.bound_hi_bits = transmute(u64)rec.bound_hi
		return 1
	}

	out.bound_kind = BOUND_KIND_REFUSED_CLOSED
	out.accepted = 0
	out.refused_ok = 1 if (!ok && rec.identity == .Refused_Fail_Closed && rec.ocellus == .Bionic_Penumbra) else 0
	return 0
}

// ── Slot 9: Bionic Metasurface (SIMD4 Ternary Aperture + Fused Spell + FWHT + Receipt) ──
@(export)
w2_metasurface_probe :: proc "c" (input_tag: u64, alt_flag: u8, corrupt_flag: u8, out: ^W2_Out_64) -> u8 {
	if out == nil {
		return 0
	}
	out^ = {}

	N_CH :: 32
	M_HYP :: 12
	s: u64 = 0x2026_1221_0001_b001 ~ (input_tag * 0x9E37_79B9_7F4A_7C15)
	if alt_flag != 0 {
		s ~= 0xA5A5_5A5A_F00D_CAFE
	}
	if s == 0 {
		s = 1
	}

	h_vecs: [M_HYP][bm.MAX_BM_CHANNELS]i64
	classes: [M_HYP]u32
	for i in 0 ..< M_HYP {
		classes[i] = u32(i % 3)
		for j in 0 ..< N_CH {
			h_vecs[i][j] = i64(w2_rng_u64(&s) % 13) - 6
		}
		for j in int(classes[i]) * 4 ..< int(classes[i]) * 4 + 4 {
			h_vecs[i][j] += 12
		}
	}
	dead := (u64(1) << 2) | (u64(1) << 11) | (u64(1) << 25)
	ap := bm.compile_aperture_canonical(h_vecs[:], classes[:], N_CH, dead, 20, true, dead)

	// Real #simd[4]i64 bit-sliced ternary dot product (with +100,000 fog invariance)
	x_sig: [N_CH]i64
	for j in 0 ..< N_CH {
		x_sig[j] = h_vecs[0][j] + 100_000 + (i64(j) if alt_flag != 0 else i64(0))
	}
	simd_dot0: i64 = 0
	if ap.status == .Compiled && ap.n_rows > 0 {
		simd_dot0 = bm.ternary_dot_simd4_i64(ap.rows[0], x_sig[:], N_CH)
	}

	// Real src fused wavelet-5/3 spell evaluation
	w53, ok53 := bm.make_fused_wavelet_53_spell(32, 7)
	spell_val: i64 = 0
	if ok53 {
		spell_val = bm.eval_fused_spell(&w53, x_sig[:])
	}

	// Real v2 Organ I: Matrix-Free Pure-i64 FWHT transform
	fw_buf: [16]i64
	for i in 0 ..< 16 {
		fw_buf[i] = x_sig[i] - 100_000
	}
	fw_ok := bmv2.fwht_i64_inplace(fw_buf[:])

	root := (u64(0x9909) ~ input_tag) | u64(1)
	causal := abi2.Causal_Stamp{source_epoch = 2, available_epoch = 2, origin_root = root}
	action := abi2.Probe_Action{probe_cost = 7, is_perturbing = false, consult_region_r = 0x0F}

	rec: abi2.Ocellus_Receipt
	ok: bool
	if corrupt_flag == 1 {
		// Stale causal epoch refusal
		stale := abi2.Causal_Stamp{source_epoch = 12, available_epoch = 2, origin_root = root}
		rec, ok = bm.emit_metasurface_receipt(1, 2, &ap, .Chirality_Locked, stale, action)
	} else if corrupt_flag >= 2 {
		// Infeasible constant-difference aperture refusal
		inf_h: [2][bm.MAX_BM_CHANNELS]i64
		inf_c := [2]u32{0, 1}
		for j in 0 ..< 8 {
			inf_h[1][j] = 5
		}
		inf_ap := bm.compile_aperture_canonical(inf_h[:], inf_c[:], 8, 0, 1, true)
		rec, ok = bm.emit_metasurface_receipt(1, 2, &inf_ap, .Chirality_Locked, causal, action)
	} else {
		rec, ok = bm.emit_metasurface_receipt(1, 2, &ap, .Chirality_Locked, causal, action)
	}

	obs_b := u32(size_of(ap) + size_of(w53) + size_of(x_sig) + size_of(rec))
	out.ocellus_kind = u8(rec.ocellus)
	out.belnap = u8(rec.belnap)
	out.identity = u8(rec.identity)
	out.verdict_code = u8(ap.status)
	out.flags = u8(rec.flags & 0xFF)
	out.observed_b = obs_b
	out.probe_cost = rec.probe_cost
	out.witness_hash = rec.origin_and_witness
	out.metric_a = simd_dot0
	out.metric_b = spell_val
	out.metric_c = fw_buf[1] if fw_ok else i64(0)

	if ok && ok53 && fw_ok && ap.status == .Compiled {
		rows_i := i64(ap.n_rows)
		ch_i := i64(ap.n_channels)
		out.bound_kind = BOUND_KIND_INTEGER_EXACT
		out.accepted = 1
		out.refused_ok = 0
		out.bound_lo_bits = u64(rows_i)
		out.bound_hi_bits = u64(ch_i)
		return 1
	}

	out.bound_kind = BOUND_KIND_REFUSED_CLOSED
	out.accepted = 0
	out.refused_ok = 1 if (!ok && rec.identity == .Refused_Fail_Closed && rec.ocellus == .Bionic_Metasurface) else 0
	return 0
}

// ── Slot 10: Quantum Mind (4-Way Contextuality Triage + Real wcbwa.Causal_Clock + v2 Betti-1) ──
@(export)
w2_quantum_mind_probe :: proc "c" (input_tag: u64, alt_flag: u8, corrupt_flag: u8, out: ^W2_Out_64) -> u8 {
	if out == nil {
		return 0
	}
	context = runtime.default_context()
	out^ = {}

	pm, _ := qm.make_peres_mermin_system()
	betti1, _ := qmv2.obstruction_betti_rank(pm.rows[:6], pm.rhs[:6])

	root := (u64(0x55AA) ~ input_tag) | u64(1)
	causal := abi2.Causal_Stamp{source_epoch = 7, available_epoch = 7, origin_root = root}
	action := abi2.Probe_Action{probe_cost = 13, is_perturbing = false, consult_region_r = 0x3F}

	tr: qm.Triage_Result
	rec: abi2.Ocellus_Receipt
	ok: bool

	if corrupt_flag == 1 {
		// Lossy summary fail-closed refusal
		tr = qm.triage_context_system(&pm, true)
		rec, ok = qm.emit_quantum_mind_receipt(10, 20, tr, causal, action)
	} else if corrupt_flag >= 2 {
		// +Inf fail-closed refusal
		tr = qm.triage_context_system(&pm)
		rec, ok = qm.emit_quantum_mind_pair_tie_check(1, math.inf_f64(1), 2, 0.5, causal, 0, action)
	} else {
		switch alt_flag {
		case 0:
			// Verdict 1: .Impossible_Tapestry_Certified -> Belnap .Contested
			tr = qm.triage_context_system(&pm)
		case 1:
			// Verdict 2: .Causal_Disturbance_Or_Drift with REAL lifted wcbwa.Causal_Clock chain -> Belnap .False
			events := make([dynamic]wcbwa.Cbwa_Event, 0, 6)
			defer {
				for &ev in events {
					wcbwa.poset_event_destroy(&ev)
				}
				delete(events)
			}
			ctx_clk := wcbwa.epoch_clock_ctx_init(16, 16)
			for i in 0 ..< 6 {
				ev := wcbwa.Cbwa_Event{id = u32(i), stream_id = 0}
				if i > 0 {
					append(&ev.parents, u32(i - 1))
				}
				append(&events, ev)
				_ = wcbwa.poset_finalize_event(&events, i, &ctx_clk)
			}
			clocks: [6]wcbwa.Causal_Clock
			for i in 0 ..< 6 {
				clocks[i] = events[i].clock
			}
			pm_causal := pm
			pm_causal.causal_drift = 0.25
			tr = qm.triage_context_system(&pm_causal, false, clocks[:])
		case 2:
			// Verdict 3: .Observer_Disturbance_Signaling -> Belnap .False
			pm_sig := pm
			pm_sig.nd_max_drift = 0.60
			tr = qm.triage_context_system(&pm_sig)
		case:
			// Verdict 4: .Hidden_History_Stratified -> Belnap .False
			pm_hist := pm
			pm_hist.has_history_tags = true
			for i in 0 ..< 5 {
				pm_hist.history_id[i] = 1
			}
			pm_hist.history_id[5] = 2
			tr = qm.triage_context_system(&pm_hist)
		}
		rec, ok = qm.emit_quantum_mind_receipt(10, 20, tr, causal, action)
	}

	obs_b := u32(size_of(pm) + size_of(tr) + size_of(rec))
	out.ocellus_kind = u8(rec.ocellus)
	out.belnap = u8(rec.belnap)
	out.identity = u8(rec.identity)
	out.verdict_code = u8(tr.verdict)
	out.flags = u8(rec.flags & 0xFF)
	out.observed_b = obs_b
	out.probe_cost = rec.probe_cost
	out.witness_hash = rec.origin_and_witness
	out.metric_a = i64(tr.dual_mask)
	out.metric_b = i64(betti1)
	out.metric_c = i64(tr.core_size)

	if ok {
		out.bound_kind = BOUND_KIND_FLOAT64_INTERVAL
		out.accepted = 1
		out.refused_ok = 0
		out.bound_lo_bits = transmute(u64)rec.bound_lo
		out.bound_hi_bits = transmute(u64)rec.bound_hi
		return 1
	}

	out.bound_kind = BOUND_KIND_REFUSED_CLOSED
	out.accepted = 0
	out.refused_ok = 1 if (rec.identity == .Refused_Fail_Closed && rec.ocellus == .Quantum_Mind) else 0
	return 0
}
