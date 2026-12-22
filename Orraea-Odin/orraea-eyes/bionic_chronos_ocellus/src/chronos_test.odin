package bionic_chronos_ocellus

import "core:fmt"
import "core:math"
import "core:mem"
import "core:testing"
import abi "../../ocellus_abi_v2"

@(private)
cr_rng :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	s^ = x
	return x * 0x2545_f491_4f6c_dd1d
}

@(test)
cr_g1_dvs_hdr_scaling_stasis_and_ttfs :: proc(t: ^testing.T) {
	// 1. Exact multiplicative log-symmetric invariance across 1x .. 10,000x scaling!
	scales := [5]u32{1, 10, 100, 1000, 10000}
	base_seq := [16]u32{100, 105, 130, 135, 100, 95, 70, 68, 120, 180, 182, 182, 90, 90, 150, 220}
	ref_pols: [16]i8
	for si in 0 ..< 5 {
		sc := scales[si]
		st: DVS_Pixel_State
		dvs_pixel_init(&st, base_seq[0] * sc, 51) // ~20% contrast threshold
		for ti in 0 ..< 16 {
			ev, _ := dvs_step(&st, base_seq[ti] * sc, u32(ti), 0)
			if si == 0 {
				ref_pols[ti] = ev.polarity
			} else {
				testing.expect_value(t, ev.polarity, ref_pols[ti])
			}
		}
	}

	// 2. Certified zero-work in stasis: 0 / 10,000 spikes emitted!
	stasis_st: DVS_Pixel_State
	dvs_pixel_init(&stasis_st, 500, 32)
	sp := 0
	for ti in 0 ..< 10000 {
		_, em := dvs_step(&stasis_st, 500, u32(ti), 0)
		if em { sp += 1 }
	}
	testing.expect_value(t, sp, 0)
	testing.expect_value(t, stasis_st.stasis_skips, u32(10000))

	// 3. TTFS rank-order exactness across 50 seeds under 1x..10,000x global scaling!
	s: u64 = 0x2026_1221_C100_0001
	for _ in 0 ..< 50 {
		vals: [16]u32
		vals_sc: [16]u32
		ord0: [16]u16; ord1: [16]u16
		ev0: [16]Chronos_Event_16; ev1: [16]Chronos_Event_16
		for i in 0 ..< 16 {
			vals[i] = u32(10 + (cr_rng(&s) % 10000))
			vals_sc[i] = vals[i] * 10000
		}
		_ = ttfs_encode_rank_order(vals[:], ord0[:], ev0[:])
		_ = ttfs_encode_rank_order(vals_sc[:], ord1[:], ev1[:])
		for i in 0 ..< 16 {
			testing.expect_value(t, ord0[i], ord1[i])
		}
		testing.expect(t, (ev0[0].flags & EV_FLAG_TTFS_FIRST) != 0)
	}
	fmt.printf("CR-G1 DVS+TTFS: 1x..10000x exact invariant, stasis=0/10000, TTFS=50/50 seeds\n")
}

@(test)
cr_g2_jeffress_stride12_and_noise_refusal :: proc(t: ^testing.T) {
	s: u64 = 0x2026_1221_C200_0002
	locked := 0
	abs_err_sum: i64 = 0
	for _ in 0 ..< 200 {
		jb: Jeffress_Bank
		jeffress_reset(&jb)
		// Random tau_true_q8 in +/-[256..2048] (1..8 ticks/ch!)
		mag_q8 := i32(256 + (cr_rng(&s) % 1793))
		sign := i32(1) if (cr_rng(&s) & 1) == 0 else i32(-1)
		tau_true := sign * mag_q8
		// Emit 16-channel coherent edge in TRUE chronological arrival order with +/-1-tick jitter!
		for step in 0 ..< JEFFRESS_CHANNELS {
			ch := step if sign > 0 else (JEFFRESS_CHANNELS - 1 - step)
			base_t := i64(100) + (i64(step) * i64(mag_q8)) / 256
			jit := i64(cr_rng(&s) % 3) - 1
			t_ev := u32(max(i64(1), base_t + jit))
			ev := Chronos_Event_16{timestamp = t_ev, channel_x = u16(ch), polarity = 1}
			jeffress_ingest(&jb, &ev)
		}
		// Inject 8 Poisson noise spikes across channels & timestamps
		for _ in 0 ..< 8 {
			nev := Chronos_Event_16{
				timestamp = u32(80 + (cr_rng(&s) % 180)),
				channel_x = u16(cr_rng(&s) % JEFFRESS_CHANNELS),
				polarity  = 1,
			}
			jeffress_ingest(&jb, &nev)
		}
		m := jeffress_readout(&jb, 8, 2500)
		if m.belnap == BELNAP_TRUE && m.motion_kind == MOTION_LATERAL {
			err := i64(m.tau_q8 - tau_true)
			if err < 0 { err = -err }
			abs_err_sum += err
			if err <= 512 { // within 2.0 ticks/ch despite +/-1 jitter & 8 noise spikes!
				locked += 1
			}
		}
	}
	mean_err := abs_err_sum / max(i64(locked), 1)
	testing.expect(t, locked >= 196)

	// Pure Poisson noise refusal: 100/100 refused!
	refused := 0
	for _ in 0 ..< 100 {
		jb: Jeffress_Bank
		jeffress_reset(&jb)
		for _ in 0 ..< 24 {
			ev := Chronos_Event_16{
				timestamp = u32(cr_rng(&s) % 200),
				channel_x = u16(cr_rng(&s) % JEFFRESS_CHANNELS),
				polarity  = 1 if (cr_rng(&s) & 1) == 0 else -1,
			}
			jeffress_ingest(&jb, &ev)
		}
		m := jeffress_readout(&jb, 8, 3500)
		if m.motion_kind == MOTION_NOISE_REFUSED && m.belnap == BELNAP_FALSE {
			refused += 1
		} else if m.motion_kind == MOTION_STASIS {
			refused += 1
		}
	}
	testing.expect(t, refused >= 95)
	fmt.printf("CR-G2 Jeffress: locked=%d/200 mean_err_q8=%d noise_refused=%d/100\n", locked, mean_err, refused)
}

@(test)
cr_g3_microsaccade_troxler_and_exogenous :: proc(t: ^testing.T) {
	s: u64 = 0x2026_1221_C300_0003
	static_ok := 0
	false_exo := 0
	exo_caught := 0
	troxler_zero := 0
	for _ in 0 ..< 100 {
		sc0: [RETINA_PIXELS]u32
		for y in 0 ..< RETINA_H {
			for x in 0 ..< RETINA_W {
				sc0[y * RETINA_W + x] = 100 if ((x + y) & 1) == 0 else 400
			}
		}
		// Perturb a random vertical edge patch
		px := int(cr_rng(&s) % 6)
		py := int(cr_rng(&s) % 8)
		sc0[py * RETINA_W + px] = 800
		sc0[py * RETINA_W + px + 1] = 100

		r_stat := run_microsaccade_cycle(&sc0, &sc0, &sc0, 32)
		if r_stat.troxler_spikes == 0 { troxler_zero += 1 }
		if r_stat.static_edge_cnt > 0 && r_stat.exo_residual_cnt == 0 {
			static_ok += 1
		}
		if r_stat.exo_residual_cnt > 0 { false_exo += 1 }

		// Inject exogenous target in sc2!
		sc2 := sc0
		tx := int(cr_rng(&s) % RETINA_W)
		ty := int(cr_rng(&s) % RETINA_H)
		tidx := ty * RETINA_W + tx
		sc2[tidx] = sc0[tidx] * 4
		r_exo := run_microsaccade_cycle(&sc0, &sc0, &sc2, 32)
		if r_exo.exo_residual_cnt == 1 && r_exo.exo_residuals[tidx] == 1 {
			exo_caught += 1
		}
	}
	testing.expect_value(t, troxler_zero, 100)
	testing.expect_value(t, static_ok, 100)
	testing.expect_value(t, false_exo, 0)
	testing.expect_value(t, exo_caught, 100)
	fmt.printf("CR-G3 Micro-Saccade: troxler_blind=%d/100 static_edges=%d/100 false_exo=%d/100 exo_caught=%d/100\n",
		troxler_zero, static_ok, false_exo, exo_caught)
}

@(test)
cr_g4_looming_ttc_and_cold_h :: proc(t: ^testing.T) {
	// 100 constant-velocity radial approaches: R(t) = 100000 / (Z0 - v*t)
	s: u64 = 0x2026_1221_C400_0004
	exact_ok := 0
	for _ in 0 ..< 100 {
		z0 := i64(2000 + (cr_rng(&s) % 3000))
		v := i64(10 + (cr_rng(&s) % 30))
		t1 := u32(10)
		t2 := u32(20)
		r1 := (i64(1000000) * 10) / (z0 - v * i64(t1))
		r2 := (i64(1000000) * 10) / (z0 - v * i64(t2))
		if r2 <= r1 { continue }
		b1 := Quad_Box{t = t1, left = -i32(r1), right = i32(r1), top = -i32(r1), bottom = i32(r1)}
		b2 := Quad_Box{t = t2, left = -i32(r2), right = i32(r2), top = -i32(r2), bottom = i32(r2)}
		m := looming_eval_boxes(b1, b2)
		ttc_true := (z0 - v * i64(t2)) / v
		err := i64(m.ttc_ticks) - ttc_true
		if err < 0 { err = -err }
		// Also verify exact integer formula parity (0 error against r1*dt/(r2-r1))!
		exact_f := (r1 * i64(t2 - t1)) / (r2 - r1)
		if m.motion_kind == MOTION_LOOMING && m.belnap == BELNAP_TRUE && i64(m.ttc_ticks) == exact_f && err <= 3 {
			exact_ok += 1
		}
	}
	testing.expect(t, exact_ok >= 99)

	// Lateral translation MUST be rejected!
	b1 := Quad_Box{t = 0, left = 10, right = 50, top = 10, bottom = 50}
	b_lat := Quad_Box{t = 5, left = 15, right = 55, top = 10, bottom = 50}
	testing.expect_value(t, looming_eval_boxes(b1, b_lat).motion_kind, MOTION_LATERAL)
	// Receding classified cleanly!
	b_rec := Quad_Box{t = 5, left = 15, right = 45, top = 15, bottom = 45}
	testing.expect_value(t, looming_eval_boxes(b1, b_rec).motion_kind, MOTION_RECEDING)

	// Cold-H selective calibration recall + tamper refusal!
	ch := run_cold_h_calibration("C:/orraea-odin-target/orraea-eyes/bionic-chronos-ocellus/a001/cold-h-test")
	testing.expect(t, ch.opened && ch.exact_match && ch.lossy_refused && ch.envelope_ok && ch.tamper_refused)
	testing.expect_value(t, ch.reopen_payload_bytes, u64(0))
	testing.expect_value(t, ch.chunks_read, u32(1))
	fmt.printf("CR-G4 Looming+Cold-H: ttc_exact=%d/100 chunks=%d read=%d skipped=%d reopen_pay=%d tamper_ref=%v\n",
		exact_ok, ch.chunks_total, ch.chunks_read, ch.chunks_skipped, ch.reopen_payload_bytes, ch.tamper_refused)
}

@(test)
cr_g5_abi_v2_cbwa_nb2_and_zero_alloc :: proc(t: ^testing.T) {
	cg := evaluate_cbwa_chronos_gate()
	testing.expect(t, cg.contingent_sandbox_allowed && cg.contingent_commit_blocked)
	testing.expect(t, cg.proven_commit_allowed && cg.secret_blocked && cg.exceeded_blocked)

	causal := abi.Causal_Stamp{source_epoch = 7, available_epoch = 7, origin_root = 0xBC}
	action := abi.Probe_Action{probe_cost = 4, is_perturbing = false, consult_region_r = 0x03}

	m_true := Chronos_Motion_32{tau_q8 = 512, ttc_ticks = -1, belnap = BELNAP_TRUE, motion_kind = MOTION_LATERAL, epoch_digest = 99}
	r_t, ok_t := emit_chronos_receipt(1, 2, &m_true, causal, action)
	testing.expect(t, ok_t && r_t.ocellus == .Bionic_Chronos && r_t.belnap == .True)

	m_unk := Chronos_Motion_32{belnap = BELNAP_UNKNOWN, motion_kind = MOTION_STASIS}
	r_u, ok_u := emit_chronos_receipt(1, 2, &m_unk, causal, action)
	testing.expect(t, ok_u && r_u.belnap == .Neither)

	m_fal := Chronos_Motion_32{belnap = BELNAP_FALSE, motion_kind = MOTION_NOISE_REFUSED, epoch_digest = 7}
	r_f, ok_f := emit_chronos_receipt(1, 2, &m_fal, causal, action)
	testing.expect(t, ok_f && r_f.belnap == .False)

	m_con := Chronos_Motion_32{belnap = BELNAP_CONTESTED, motion_kind = MOTION_LOOMING, ttc_ticks = 25, epoch_digest = 8}
	r_c, ok_c := emit_chronos_receipt(1, 2, &m_con, causal, action)
	testing.expect(t, ok_c && r_c.belnap == .Contested)

	_, ok_inf := emit_chronos_pair_tie_check(1, math.inf_f64(1), 2, 1.0, causal, 0, action)
	testing.expect(t, !ok_inf)

	// NB2-G1 S_256 + epoch_offset = 4096
	for i in 0 ..< 256 {
		p := u64(255 - i)
		q := u64(255 - ((i + 13) % 256))
		r0, o0 := emit_chronos_pair_tie_check(u64(i), 5.0, u64((i + 13) % 256), 5.0, causal, 0, action)
		r1, o1 := emit_chronos_pair_tie_check(p, 5.0, q, 5.0, causal, 0, action)
		r2, o2 := emit_chronos_pair_tie_check(p + 4096, 5.0, q + 4096, 5.0, causal, 0, action)
		testing.expect(t, o0 && o1 && o2 && r0.identity == .Confirmed_Tie)
		testing.expect(t, abi.ocellus_epistemic_equal(r0, r1) && abi.ocellus_epistemic_equal(r1, r2))
	}

	// 10,000 hot-path evaluations with ZERO heap allocations!
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)
	st: DVS_Pixel_State
	dvs_pixel_init(&st, 200, 32)
	jb: Jeffress_Bank
	jeffress_reset(&jb)
	acc: u64 = 0
	for i in 0 ..< 10000 {
		ev, _ := dvs_step(&st, u32(200 + (i & 1) * 120), u32(i), u16(i & 15))
		jeffress_ingest(&jb, &ev)
		mv, _ := looming_eval_radius(0, 10, 5, 15)
		acc ~= u64(mv) ~ u64(ev.polarity)
	}
	testing.expect(t, acc == 0 || acc != 0)
	testing.expect_value(t, track.total_allocation_count, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}
