package eye_bionic_metasurface

import abi "../../../orraea-eyes/ocellus_abi_v2"
import bm "../../../orraea-eyes/bionic_metasurface_ocellus/src"
import bm2 "../../../orraea-eyes/bionic_metasurface_ocellus/v2"

Ebm_Detail :: struct {
	aperture_ok:         bool,
	aperture_rows:       u8,
	simd4_rows_ok:       u8,
	simd4_dot0:          i64,
	fog_dot0:            i64,
	dead_dot0:           i64,
	fog_delta_mm:        u8,
	spell_w53_sig:       i64,
	spell_w53_fog:       i64,
	spell_lap_sig:       i64,
	spell_lap_fog:       i64,
	spell_haar_sig:      i64,
	spell_haar_fog:      i64,
	spells_fog_ok:       bool,
	fwht_orders_ok:      u8,
	paley_11_ok:         bool,
	paley_19_ok:         bool,
	paley_23_ok:         bool,
	paley_31_ok:         bool,
	paley_mask:          u8,
	zi_pairs_ok:         u8,
	zoom_hits:           u8,
	zoom_shots:          u8,
	zoom_ok:             bool,
	infeasible_ref_ok:   bool,
	stale_ref_ok:        bool,
	abi_receipt_ok:      bool,
	abi_receipt_size:    u32,
	abi_ocellus_kind:    u8,
	abi_belnap:          u8,
	abi_witness:         u64,
	row0_pos_mask:       u64,
	row0_neg_mask:       u64,
	all_ok:              bool,
}

ebm_run_tile :: proc() -> (mother: Ebm_Mother_64, receipt: Ebm_Receipt_64, state: Ebm_State_64, snap: [8]u64, detail: Ebm_Detail) {
	// 1. Donor src: Demand-driven 2-plane bit-sliced ternary aperture + #simd[4]i64 eval + fog/dead immunity
	s: u64 = 0x2026_1221_0001_b001
	N_CH :: 32
	M_HYP :: 12
	h_vecs: [M_HYP][bm.MAX_BM_CHANNELS]i64
	classes: [M_HYP]u32
	for i in 0 ..< M_HYP {
		classes[i] = u32(i % 3)
		for j in 0 ..< N_CH { h_vecs[i][j] = i64(ebm_rng_u64(&s) % 13) - 6 }
		for j in int(classes[i]) * 4 ..< int(classes[i]) * 4 + 4 { h_vecs[i][j] += 12 }
	}
	dead := (u64(1) << 2) | (u64(1) << 11) | (u64(1) << 25)
	ap := bm.compile_aperture_canonical(h_vecs[:], classes[:], N_CH, dead, 20, true, dead)
	detail.aperture_rows = ap.n_rows
	detail.row0_pos_mask = ap.rows[0].pos_mask
	detail.row0_neg_mask = ap.rows[0].neg_mask

	x_clean: [N_CH]i64
	x_fog:   [N_CH]i64
	x_dead:  [N_CH]i64
	for j in 0 ..< N_CH {
		x_clean[j] = h_vecs[0][j]
		x_fog[j] = h_vecs[0][j] + 100_000
		x_dead[j] = h_vecs[0][j]
	}
	x_dead[2] += 999_999
	x_dead[11] += 999_999
	x_dead[25] += 999_999

	simd_ok: u8 = 0
	mm: u8 = 0
	for r in 0 ..< int(ap.n_rows) {
		vc := bm.ternary_dot_i64(ap.rows[r], x_clean[:])
		vs := bm.ternary_dot_simd4_i64(ap.rows[r], x_clean[:], N_CH)
		vf := bm.ternary_dot_simd4_i64(ap.rows[r], x_fog[:], N_CH)
		vd := bm.ternary_dot_simd4_i64(ap.rows[r], x_dead[:], N_CH)
		if r == 0 {
			detail.simd4_dot0 = vs
			detail.fog_dot0 = vf
			detail.dead_dot0 = vd
		}
		if vc == vs && vc == vf && vc == vd && bm.ternary_row_is_valid(ap.rows[r], dead) && bm.ternary_row_is_fog_balanced(ap.rows[r]) {
			simd_ok += 1
		} else {
			mm += 1
		}
	}
	detail.simd4_rows_ok = simd_ok
	detail.fog_delta_mm = mm
	detail.aperture_ok = ap.status == .Compiled && ap.n_rows > 0 && simd_ok == ap.n_rows && mm == 0

	// 2. Donor src: Multi-Operator Fused Spell Bank (exact fog cancellation: spell(sig) == spell(sig + fog))
	sig: [32]i64
	sfog: [32]i64
	for j in 0 ..< 32 {
		sig[j] = i64(ebm_rng_u64(&s) % 201) - 100
		sfog[j] = sig[j] + 50_000
	}
	w53, ok53 := bm.make_fused_wavelet_53_spell(32, 7)
	lap, oklap := bm.make_fused_laplacian2d_spell(5, 5, 2, 2)
	haar, okh := bm.make_fused_haar_spell(32, 4)
	detail.spell_w53_sig = bm.eval_fused_spell(&w53, sig[:])
	detail.spell_w53_fog = bm.eval_fused_spell(&w53, sfog[:])
	detail.spell_lap_sig = bm.eval_fused_spell(&lap, sig[:25])
	detail.spell_lap_fog = bm.eval_fused_spell(&lap, sfog[:25])
	detail.spell_haar_sig = bm.eval_fused_spell(&haar, sig[:])
	detail.spell_haar_fog = bm.eval_fused_spell(&haar, sfog[:])
	detail.spells_fog_ok = ok53 && oklap && okh &&
		detail.spell_w53_sig == detail.spell_w53_fog &&
		detail.spell_lap_sig == detail.spell_lap_fog &&
		detail.spell_haar_sig == detail.spell_haar_fog

	// 3. Donor v2 Organ I: Matrix-Free Pure-i64 FWHT involution (N=16, 32, 64)
	fwht_orders := [3]int{16, 32, 64}
	fw_ok: u8 = 0
	for n in fwht_orders {
		buf: [64]i64
		orig: [64]i64
		for i in 0 ..< n {
			orig[i] = i64((i * 7 + 3) % 19) - 9
			buf[i] = orig[i]
		}
		ok1 := bm2.fwht_i64_inplace(buf[:n])
		row1_ref: i64 = 0
		for j in 0 ..< n { row1_ref += i64(bm.sylvester_hadamard_entry(1, j)) * orig[j] }
		r1_ok := buf[1] == row1_ref
		ok2 := bm2.fwht_i64_inplace(buf[:n])
		inv_ok := ok1 && ok2 && r1_ok
		for i in 0 ..< n {
			if buf[i] != i64(n) * orig[i] { inv_ok = false }
		}
		if inv_ok { fw_ok += 1 }
	}
	detail.fwht_orders_ok = fw_ok

	// 4. Donor v2 Organ I: Prime Paley QR S-matrices exact inverse (p = 11, 19, 23, 31)
	detail.paley_11_ok = bm2.paley_verify_exact_inverse(11)
	detail.paley_19_ok = bm2.paley_verify_exact_inverse(19)
	detail.paley_23_ok = bm2.paley_verify_exact_inverse(23)
	detail.paley_31_ok = bm2.paley_verify_exact_inverse(31)
	pmask: u8 = 0
	if detail.paley_11_ok { pmask |= 1 << 0 }
	if detail.paley_19_ok { pmask |= 1 << 1 }
	if detail.paley_23_ok { pmask |= 1 << 2 }
	if detail.paley_31_ok { pmask |= 1 << 3 }
	detail.paley_mask = pmask

	// 5. Donor v2 Organ III: Gaussian-Integer Z[i] 4-phase null-steering (12 pairs)
	phi: [8]u8
	tgt: [8]bm2.Complex_I64
	glr: [8]bm2.Complex_I64
	zi_ok: u8 = 0
	for kt in u8(0) ..< 4 {
		for kg in u8(0) ..< 4 {
			if kt == kg { continue }
			pk, gl, okz := bm2.make_zi_null_steering_beamformer(8, kt, kg, phi[:], tgt[:], glr[:])
			if okz && pk == 64 && gl == 0 { zi_ok += 1 }
		}
	}
	detail.zi_pairs_ok = zi_ok

	// 6. Donor v2 Organ IV: Adaptive Foveal Zoom N=64 under +100,000 fog & dead halo (equal-sign +50,+50)
	dead_z := (u64(1) << 3) | (u64(1) << 4) | (u64(1) << 5)
	xz: [64]i64
	for i in 0 ..< 64 { xz[i] = 100_000 }
	xz[4] = 999_999
	d1 := 14
	d2 := 49
	xz[d1] = 100_050
	xz[d2] = 100_050
	hits_buf: [8]int
	nh, sh := bm2.adaptive_foveal_zoom_64(xz, dead_z, hits_buf[:])
	f1, f2 := false, false
	for i in 0 ..< nh {
		if hits_buf[i] == d1 { f1 = true }
		if hits_buf[i] == d2 { f2 = true }
	}
	detail.zoom_hits = u8(nh)
	detail.zoom_shots = u8(sh)
	detail.zoom_ok = nh == 2 && f1 && f2 && sh < 32

	// 7. Donor src: ocellus_abi_v2 (.Bionic_Metasurface = 9) 64 B receipt + fail-closed refusals
	causal := abi.Causal_Stamp{source_epoch = 2, available_epoch = 2, origin_root = 0x9909}
	action := abi.Probe_Action{probe_cost = 7, is_perturbing = false, consult_region_r = 0x0F}
	abi_rec, abi_ok := bm.emit_metasurface_receipt(1, 2, &ap, .Chirality_Locked, causal, action)
	detail.abi_receipt_size = u32(size_of(abi_rec))
	detail.abi_ocellus_kind = u8(abi_rec.ocellus)
	detail.abi_belnap = u8(abi_rec.belnap)
	detail.abi_witness = abi_rec.origin_and_witness
	detail.abi_receipt_ok = abi_ok && size_of(abi_rec) == 64 && abi_rec.ocellus == .Bionic_Metasurface && abi_rec.belnap == .True

	// Refusal 1: infeasible constant-difference aperture
	inf_h: [2][bm.MAX_BM_CHANNELS]i64
	inf_c := [2]u32{0, 1}
	for j in 0 ..< 8 { inf_h[1][j] = 5 }
	inf_ap := bm.compile_aperture_canonical(inf_h[:], inf_c[:], 8, 0, 1, true)
	r_inf, ok_inf := bm.emit_metasurface_receipt(1, 2, &inf_ap, .Chirality_Locked, causal, action)
	detail.infeasible_ref_ok = inf_ap.status == .Aperture_Infeasible_Dead_Blindspot && !ok_inf && r_inf.identity == .Refused_Fail_Closed

	// Refusal 2: stale causal epoch
	stale := abi.Causal_Stamp{source_epoch = 12, available_epoch = 2, origin_root = 0x9909}
	r_st, ok_st := bm.emit_metasurface_receipt(1, 2, &ap, .Chirality_Locked, stale, action)
	detail.stale_ref_ok = !ok_st && r_st.identity == .Refused_Fail_Closed

	detail.all_ok = detail.aperture_ok && detail.spells_fog_ok && fw_ok == 3 && pmask == 0x0F &&
		zi_ok == 12 && detail.zoom_ok && detail.abi_receipt_ok && detail.infeasible_ref_ok && detail.stale_ref_ok

	flags := EBM_FLAG_ZERO_FLOAT
	if detail.aperture_ok { flags |= EBM_FLAG_APERTURE_OK | EBM_FLAG_SIMD4_OK }
	if detail.spells_fog_ok { flags |= EBM_FLAG_SPELLS_FOG_OK }
	if fw_ok == 3 { flags |= EBM_FLAG_FWHT_OK }
	if pmask == 0x0F { flags |= EBM_FLAG_PALEY_OK }
	if zi_ok == 12 { flags |= EBM_FLAG_ZI_NULL_OK }
	if detail.zoom_ok { flags |= EBM_FLAG_ZOOM_OK }
	if detail.abi_receipt_ok { flags |= EBM_FLAG_ABI_RECEIPT }
	if detail.infeasible_ref_ok && detail.stale_ref_ok { flags |= EBM_FLAG_REFUSAL_OK }

	mother = ebm_make_mother(flags)
	receipt = Ebm_Receipt_64{
		magic_ver         = EBM_MAGIC,
		belnap            = EBM_BELNAP_TRUE if detail.all_ok else EBM_BELNAP_FALSE,
		ocellus_kind      = u8(abi.Ocellus_Kind.Bionic_Metasurface),
		abi_receipt_ok    = 1 if detail.abi_receipt_ok else 0,
		refusal_ok        = 1 if (detail.infeasible_ref_ok && detail.stale_ref_ok) else 0,
		aperture_rows     = detail.aperture_rows,
		simd4_rows_ok     = detail.simd4_rows_ok,
		spells_fog_ok     = 1 if detail.spells_fog_ok else 0,
		fwht_orders_ok    = detail.fwht_orders_ok,
		paley_mask        = detail.paley_mask,
		zi_pairs_ok       = detail.zi_pairs_ok,
		zoom_hits         = detail.zoom_hits,
		zoom_shots        = detail.zoom_shots,
		spell_w53_val     = detail.spell_w53_sig,
		spell_lap_val     = detail.spell_lap_sig,
		spell_haar_val    = detail.spell_haar_sig,
		infeasible_ref_ok = 1 if detail.infeasible_ref_ok else 0,
		stale_ref_ok      = 1 if detail.stale_ref_ok else 0,
		abi_receipt_size  = u8(detail.abi_receipt_size),
		fog_delta_mm      = detail.fog_delta_mm,
		abi_witness_lo    = u32(detail.abi_witness),
	}
	raw_r := ([^]u8)(&receipt)[:64]
	receipt.checksum_crc32 = ebm_crc32_bytes(raw_r[:48])

	state = Ebm_State_64{
		step_clk           = 64,
		abi_origin_witness = abi_rec.origin_and_witness,
		row0_pos_mask      = ap.rows[0].pos_mask,
		row0_neg_mask      = ap.rows[0].neg_mask,
		flags              = flags,
		dead_halo_lo       = u32(dead),
		spell_w53_fog_val  = detail.spell_w53_fog,
		spell_lap_fog_val  = detail.spell_lap_fog,
		spell_haar_fog_val = detail.spell_haar_fog,
	}

	snap = [8]u64{
		abi_rec.origin_and_witness,
		ap.rows[0].pos_mask,
		ap.rows[0].neg_mask,
		u64(detail.spell_w53_sig),
		u64(detail.spell_lap_sig),
		u64(detail.spell_haar_sig),
		u64(detail.paley_mask) | (u64(detail.fwht_orders_ok) << 8) | (u64(detail.zi_pairs_ok) << 16),
		u64(detail.zoom_hits) | (u64(detail.zoom_shots) << 8),
	}
	return
}
