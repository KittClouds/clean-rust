package eye_bionic_chronos

import abi "../../../orraea-eyes/ocellus_abi_v2"
import cr "../../../orraea-eyes/bionic_chronos_ocellus/src"
import cr2 "../../../orraea-eyes/bionic_chronos_ocellus/v2"

Ebc_Detail :: struct {
	dvs_scale_ok:         bool,
	dvs_stasis_skips:     u32,
	ttfs_scale_ok:        bool,
	jeffress_tau_q8:      i32,
	jeffress_peak_votes:  u16,
	jeffress_noise_ref:   bool,
	saccade_static_cnt:   u16,
	saccade_exo_cnt:      u16,
	saccade_exo_caught:   bool,
	looming_ttc:          i32,
	looming_lat_rejected: bool,
	looming_rec_ok:       bool,
	j2d_tau_x_q8:         i32,
	j2d_tau_y_q8:         i32,
	j2d_ok:               bool,
	j2d_votes_x:          u32,
	j2d_votes_y:          u32,
	rstdp_init_w:         [2][2]i16,
	rstdp_final_w:        [2][2]i16,
	rstdp_hits:           u16,
	rstdp_trials:         u16,
	rstdp_rew_w00:        i16,
	rstdp_pun_w00:        i16,
	rstdp_adapted_ok:     bool,
	multi_locked_mask:    u8,
	multi_ttc:            [4]i32,
	multi_kinds:          [4]u8,
	multi_ok:             bool,
	abi_receipt_ok:       bool,
	abi_receipt_size:     u32,
	abi_ocellus_kind:     u8,
	abi_belnap:           u8,
	abi_identity:         u8,
	abi_witness:          u64,
	refusal_stale_ok:     bool,
	all_ok:               bool,
}

ebc_run_tile :: proc() -> (mother: Ebc_Mother_64, receipt: Ebc_Receipt_64, state: Ebc_State_64, snap: [8]u64, detail: Ebc_Detail) {
	// 1. Donor src: DVS HDR scaling invariance (1x..10,000x) + stasis zero-work
	scales := [5]u32{1, 10, 100, 1000, 10000}
	base_seq := [16]u32{100, 105, 130, 135, 100, 95, 70, 68, 120, 180, 182, 182, 90, 90, 150, 220}
	ref_pols: [16]i8
	dvs_ok := true
	for si in 0 ..< 5 {
		st: cr.DVS_Pixel_State
		cr.dvs_pixel_init(&st, base_seq[0] * scales[si], 51)
		for ti in 0 ..< 16 {
			ev, _ := cr.dvs_step(&st, base_seq[ti] * scales[si], u32(ti), 0)
			if si == 0 {
				ref_pols[ti] = ev.polarity
			} else if ev.polarity != ref_pols[ti] {
				dvs_ok = false
			}
		}
	}
	stasis_st: cr.DVS_Pixel_State
	cr.dvs_pixel_init(&stasis_st, 500, 32)
	stasis_spikes := 0
	for ti in 0 ..< 10000 {
		_, em := cr.dvs_step(&stasis_st, 500, u32(ti), 0)
		if em { stasis_spikes += 1 }
	}
	detail.dvs_scale_ok = dvs_ok && stasis_spikes == 0 && stasis_st.stasis_skips == 10000
	detail.dvs_stasis_skips = stasis_st.stasis_skips

	// 2. Donor src: TTFS rank-order invariance (1x vs 10,000x)
	rng: u64 = 0x2026_1221_C100_0001
	vals: [16]u32
	vals_sc: [16]u32
	ord0: [16]u16
	ord1: [16]u16
	ev0: [16]cr.Chronos_Event_16
	ev1: [16]cr.Chronos_Event_16
	for i in 0 ..< 16 {
		vals[i] = u32(10 + (ebc_rng_u64(&rng) % 10000))
		vals_sc[i] = vals[i] * 10000
	}
	_ = cr.ttfs_encode_rank_order(vals[:], ord0[:], ev0[:])
	_ = cr.ttfs_encode_rank_order(vals_sc[:], ord1[:], ev1[:])
	ttfs_ok := (ev0[0].flags & cr.EV_FLAG_TTFS_FIRST) != 0
	for i in 0 ..< 16 {
		if ord0[i] != ord1[i] { ttfs_ok = false }
	}
	detail.ttfs_scale_ok = ttfs_ok

	// 3. Donor src: 1D Stride-1+2 Jeffress_Bank (coherent +2 ticks/ch) + Poisson noise refusal
	jb: cr.Jeffress_Bank
	cr.jeffress_reset(&jb)
	for ch in 0 ..< cr.JEFFRESS_CHANNELS {
		ev := cr.Chronos_Event_16{timestamp = u32(100 + 2 * ch), channel_x = u16(ch), polarity = 1}
		cr.jeffress_ingest(&jb, &ev)
	}
	j_mot := cr.jeffress_readout(&jb, 8, 2500)
	detail.jeffress_tau_q8 = j_mot.tau_q8
	detail.jeffress_peak_votes = j_mot.peak_votes

	jb_noise: cr.Jeffress_Bank
	cr.jeffress_reset(&jb_noise)
	for _ in 0 ..< 24 {
		nev := cr.Chronos_Event_16{
			timestamp = u32(ebc_rng_u64(&rng) % 200),
			channel_x = u16(ebc_rng_u64(&rng) % cr.JEFFRESS_CHANNELS),
			polarity  = 1 if (ebc_rng_u64(&rng) & 1) == 0 else -1,
		}
		cr.jeffress_ingest(&jb_noise, &nev)
	}
	jn_mot := cr.jeffress_readout(&jb_noise, 8, 3500)
	detail.jeffress_noise_ref = (jn_mot.motion_kind == cr.MOTION_NOISE_REFUSED && jn_mot.belnap == cr.BELNAP_FALSE) || (jn_mot.motion_kind == cr.MOTION_STASIS)

	// 4. Donor src: Micro-saccade static edge recovery + exogenous target detection
	sc0: [cr.RETINA_PIXELS]u32
	for y in 0 ..< cr.RETINA_H {
		for x in 0 ..< cr.RETINA_W {
			sc0[y * cr.RETINA_W + x] = 100 if ((x + y) & 1) == 0 else 400
		}
	}
	sc0[2 * cr.RETINA_W + 3] = 800
	sc0[2 * cr.RETINA_W + 4] = 100
	r_stat := cr.run_microsaccade_cycle(&sc0, &sc0, &sc0, 32)
	sc2 := sc0
	tidx := 5 * cr.RETINA_W + 2
	sc2[tidx] = sc0[tidx] * 4
	r_exo := cr.run_microsaccade_cycle(&sc0, &sc0, &sc2, 32)
	detail.saccade_static_cnt = r_stat.static_edge_cnt
	detail.saccade_exo_cnt = r_exo.exo_residual_cnt
	detail.saccade_exo_caught = (r_stat.troxler_spikes == 0 && r_stat.static_edge_cnt > 0 && r_stat.exo_residual_cnt == 0 && r_exo.exo_residual_cnt == 1 && r_exo.exo_residuals[tidx] == 1)

	// 5. Donor v2 Organ I: 2D Jeffress Optical Flow Plane (tau_x_q8=512, tau_y_q8=256)
	j2: cr2.Jeffress_2D
	cr2.j2d_reset(&j2)
	for y in 0 ..< cr.RETINA_H {
		for x in 0 ..< cr.RETINA_W {
			ev := cr.Chronos_Event_16{timestamp = u32(10 + 2 * x + y), channel_x = u16(x), channel_y = u16(y), polarity = 1}
			cr2.j2d_ingest(&j2, &ev)
		}
	}
	tx, ty, ox, oy := cr2.j2d_readout(&j2)
	detail.j2d_tau_x_q8 = tx
	detail.j2d_tau_y_q8 = ty
	detail.j2d_votes_x = j2.votes_x
	detail.j2d_votes_y = j2.votes_y
	detail.j2d_ok = ox && oy && tx == 512 && ty == 256

	// 6. Donor v2 Organ II: Pure-integer LIF + 3-factor R-STDP directional reflex
	rf: cr2.RSTDP_Reflex
	cr2.rstdp_init(&rf)
	detail.rstdp_init_w = rf.w
	for ep in 0 ..< 80 {
		dir := u8(ep & 1)
		out := cr2.rstdp_step(&rf, dir, 0)
		rew := i16(1) if out == dir else i16(-1)
		_ = cr2.rstdp_step(&rf, dir, rew)
	}
	hits: u16 = 0
	for ep in 0 ..< 20 {
		dir := u8(ep & 1)
		if cr2.rstdp_step(&rf, dir, 0) == dir { hits += 1 }
	}
	detail.rstdp_final_w = rf.w
	detail.rstdp_hits = hits
	detail.rstdp_trials = 20
	// Directional single-step reward (+1) vs punishment (-1) probe on fresh RSTDP_Reflex
	rf_rew: cr2.RSTDP_Reflex
	cr2.rstdp_init(&rf_rew)
	_ = cr2.rstdp_step(&rf_rew, 0, 1)
	rf_pun: cr2.RSTDP_Reflex
	cr2.rstdp_init(&rf_pun)
	_ = cr2.rstdp_step(&rf_pun, 0, -1)
	detail.rstdp_rew_w00 = rf_rew.w[0][0]
	detail.rstdp_pun_w00 = rf_pun.w[0][0]
	detail.rstdp_adapted_ok = hits >= 18 && rf.w != detail.rstdp_init_w && rf_rew.w[0][0] > detail.rstdp_init_w[0][0] && rf_pun.w[0][0] < detail.rstdp_init_w[0][0]

	// 7. Donor v2 Organ III: Multi-target looming separation (radial TTC=40 vs lateral vs receding)
	b1 := [3]cr.Quad_Box{
		{t = 10, left = 10, right = 30, top = 10, bottom = 30},
		{t = 10, left = -20, right = 20, top = -20, bottom = 20},
		{t = 10, left = -30, right = 30, top = -30, bottom = 30},
	}
	b2 := [3]cr.Quad_Box{
		{t = 20, left = 18, right = 38, top = 10, bottom = 30},
		{t = 20, left = -25, right = 25, top = -25, bottom = 25},
		{t = 20, left = -20, right = 20, top = -20, bottom = 20},
	}
	rep := cr2.separate_looming_targets(b1[:], b2[:])
	detail.multi_locked_mask = rep.locked_mask
	detail.multi_ttc = rep.ttc
	detail.multi_kinds = rep.kinds
	detail.looming_ttc = rep.ttc[1]
	detail.looming_lat_rejected = rep.kinds[0] == cr.MOTION_LATERAL
	detail.looming_rec_ok = rep.kinds[2] == cr.MOTION_RECEDING
	detail.multi_ok = rep.locked_mask == u8(0b010) && rep.kinds[0] == cr.MOTION_LATERAL && rep.kinds[1] == cr.MOTION_LOOMING && rep.ttc[1] == 40 && rep.kinds[2] == cr.MOTION_RECEDING

	// 8. Donor src: ocellus_abi_v2 (.Bionic_Chronos = 7) 64 B receipt + fail-closed refusal check
	causal := abi.Causal_Stamp{source_epoch = 7, available_epoch = 7, origin_root = 0xBC07}
	action := abi.Probe_Action{probe_cost = 4, is_perturbing = false, consult_region_r = 0x03}
	m_loom := cr.looming_eval_boxes(b1[1], b2[1])
	abi_rec, abi_ok := cr.emit_chronos_receipt(1, 2, &m_loom, causal, action)
	detail.abi_receipt_size = u32(size_of(abi_rec))
	detail.abi_ocellus_kind = u8(abi_rec.ocellus)
	detail.abi_belnap = u8(abi_rec.belnap)
	detail.abi_identity = u8(abi_rec.identity)
	detail.abi_witness = abi_rec.origin_and_witness
	detail.abi_receipt_ok = abi_ok && size_of(abi_rec) == 64 && abi_rec.ocellus == .Bionic_Chronos && abi_rec.belnap == .True && abi_rec.identity == .Confirmed_Distinct

	stale_causal := abi.Causal_Stamp{source_epoch = 99, available_epoch = 7, origin_root = 0xBC07}
	ref_rec, ref_ok := cr.emit_chronos_receipt(1, 2, &m_loom, stale_causal, action)
	detail.refusal_stale_ok = !ref_ok && ref_rec.identity == .Refused_Fail_Closed && ref_rec.ocellus == .Bionic_Chronos

	detail.all_ok = detail.dvs_scale_ok && detail.ttfs_scale_ok && j_mot.belnap == cr.BELNAP_TRUE && j_mot.tau_q8 == 512 &&
		detail.jeffress_noise_ref && detail.saccade_exo_caught && detail.j2d_ok && detail.rstdp_adapted_ok &&
		detail.multi_ok && detail.abi_receipt_ok && detail.refusal_stale_ok

	flags := EBC_FLAG_ZERO_FLOAT
	if detail.dvs_scale_ok && detail.ttfs_scale_ok { flags |= EBC_FLAG_DVS_TTFS_OK }
	if j_mot.belnap == cr.BELNAP_TRUE && j_mot.tau_q8 == 512 && detail.jeffress_noise_ref { flags |= EBC_FLAG_JEFFRESS_OK }
	if detail.saccade_exo_caught { flags |= EBC_FLAG_SACCADE_OK }
	if detail.looming_ttc == 40 && detail.looming_lat_rejected && detail.looming_rec_ok { flags |= EBC_FLAG_LOOMING_OK }
	if detail.j2d_ok { flags |= EBC_FLAG_V2_J2D_OK }
	if detail.rstdp_adapted_ok { flags |= EBC_FLAG_V2_RSTDP_OK }
	if detail.multi_ok { flags |= EBC_FLAG_V2_MULTIT_OK }
	if detail.abi_receipt_ok { flags |= EBC_FLAG_ABI_RECEIPT }
	if detail.refusal_stale_ok { flags |= EBC_FLAG_REFUSAL_OK }

	mother = ebc_make_mother(flags)
	receipt = Ebc_Receipt_64{
		magic_ver          = EBC_MAGIC,
		belnap             = EBC_BELNAP_TRUE if detail.all_ok else EBC_BELNAP_FALSE,
		ocellus_kind       = u8(abi.Ocellus_Kind.Bionic_Chronos),
		abi_receipt_ok     = 1 if detail.abi_receipt_ok else 0,
		refusal_ok         = 1 if detail.refusal_stale_ok else 0,
		dvs_stasis_skips   = detail.dvs_stasis_skips,
		jeffress_tau_q8    = detail.jeffress_tau_q8,
		j2d_tau_x_q8       = detail.j2d_tau_x_q8,
		j2d_tau_y_q8       = detail.j2d_tau_y_q8,
		rstdp_hits         = detail.rstdp_hits,
		rstdp_w00          = detail.rstdp_final_w[0][0],
		rstdp_w01          = detail.rstdp_final_w[0][1],
		rstdp_w10          = detail.rstdp_final_w[1][0],
		rstdp_w11          = detail.rstdp_final_w[1][1],
		multi_locked_mask  = detail.multi_locked_mask,
		looming_ttc_ticks  = detail.looming_ttc,
		noise_refused      = 1 if detail.jeffress_noise_ref else 0,
		ttfs_scale_ok      = 1 if detail.ttfs_scale_ok else 0,
		saccade_exo_caught = 1 if detail.saccade_exo_caught else 0,
		abi_receipt_size   = u8(detail.abi_receipt_size),
	}
	raw_r := ([^]u8)(&receipt)[:64]
	receipt.checksum_crc32 = ebc_crc32_bytes(raw_r[:48])

	state = Ebc_State_64{
		step_clk           = 10000,
		epoch_digest       = j_mot.epoch_digest,
		abi_origin_witness = abi_rec.origin_and_witness,
		flags              = flags,
		dvs_scale_checks   = 5,
		rstdp_eval_trials  = detail.rstdp_trials,
		saccade_static_cnt = detail.saccade_static_cnt,
		saccade_exo_cnt    = detail.saccade_exo_cnt,
		j2d_votes_x        = detail.j2d_votes_x,
		j2d_votes_y        = detail.j2d_votes_y,
		multi_ttc_1        = detail.multi_ttc[1],
	}

	snap = [8]u64{
		j_mot.epoch_digest,
		abi_rec.origin_and_witness,
		u64(u32(detail.j2d_tau_x_q8)) | (u64(u32(detail.j2d_tau_y_q8)) << 32),
		u64(u16(detail.rstdp_final_w[0][0])) | (u64(u16(detail.rstdp_final_w[0][1])) << 16) | (u64(u16(detail.rstdp_final_w[1][0])) << 32) | (u64(u16(detail.rstdp_final_w[1][1])) << 48),
		u64(detail.rstdp_hits),
		u64(detail.multi_locked_mask),
		u64(u32(detail.looming_ttc)),
		u64(detail.dvs_stasis_skips),
	}
	return
}
