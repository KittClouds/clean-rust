package eye_bionic_penumbra

import "core:math"
import abi "../../../orraea-eyes/ocellus_abi_v2"
import cw "../../../orraea-eyes/copy_wheel_ocellus/src"
import cw2 "../../../orraea-eyes/copy_wheel_ocellus/v2"

Ebp_Detail :: struct {
	crt_ok:             bool,
	crt_deg:            u8,
	crt_denom:          u8,
	crt_pred_hits:      u8,
	crt7_ok:            bool,
	fp_k16_refused:     bool,
	mealy_ok:           bool,
	mealy_states:       u8,
	mealy_queries:      u64,
	mealy_dp_val:       i64,
	prony2_locked:      bool,
	prony2_snr_x100:    u32,
	prony2_rel_err_1e6: u32,
	block2_ok:          bool,
	block2_denom:       u8,
	block2_m1:          [2][2]i16,
	block2_m2:          [2][2]i16,
	block2_pred_hits:   u8,
	prony4_locked:      bool,
	prony4_snr_x100:    u32,
	prony4_rel_err_1e6: u32,
	prony4_noise_fp:    u32,
	homing_found:       bool,
	homing_len:         u8,
	homing_word:        [8]u8,
	homing_ok:          bool,
	minimax_ok:         bool,
	minimax_f0:         i64,
	minimax_f1:         i64,
	minimax_f2:         i64,
	abi_receipt_ok:     bool,
	abi_receipt_size:   u32,
	abi_ocellus_kind:   u8,
	abi_belnap:         u8,
	abi_witness:        u64,
	feint_refusal_ok:   bool,
	stoch_refusal_ok:   bool,
	inf_pos_refused:    bool,
	inf_neg_refused:    bool,
	all_ok:             bool,
}

ebp_run_tile :: proc() -> (mother: Ebp_Mother_64, receipt: Ebp_Receipt_64, state: Ebp_State_64, snap: [8]u64, detail: Ebp_Detail) {
	// 1. Donor src: CRT-BM rational recurrence theft (deg-6 denom=2 + 10^15-scale denom=7)
	price: [20]i128
	c4 := [4]i128{1, 0, -1, 0}
	s4 := [4]i128{0, 1, 0, -1}
	for i in 0 ..< 20 {
		alt: i128 = 1 if (i % 2 == 0) else -1
		price[i] = 50_000 + 7 * i128(i) + 120 * alt + 300 * c4[i % 4] + 200 * s4[i % 4] + (i128(1) << uint(20 - i))
	}
	rp := cw.steal_rational_crt_bm(price[:16], 8, 4)
	pbuf: [20]i128
	for i in 0 ..< 16 { pbuf[i] = price[i] }
	pred_hits: u8 = 0
	if rp.verdict == .Playbook_Locked_Rational {
		for i in 16 ..< 20 {
			v, ok := cw.eval_rational_one_step(pbuf[:i], rp.denom, rp.coeffs[:rp.degree])
			if ok && v == price[i] { pred_hits += 1 }
			pbuf[i] = v
		}
	}
	detail.crt_deg = rp.degree
	detail.crt_denom = u8(rp.denom)
	detail.crt_pred_hits = pred_hits
	detail.crt_ok = rp.verdict == .Playbook_Locked_Rational && rp.degree == 6 && rp.denom == 2 && pred_hits == 4

	p7: i128 = 1
	for _ in 0 ..< 15 { p7 *= 7 }
	s7: [16]i128
	s7[0] = p7; s7[1] = 2 * p7; s7[2] = 5 * p7
	for i := 3; i < 16; i += 1 {
		s7[i] = (3 * s7[i - 1] - s7[i - 2] + 5 * s7[i - 3]) / 7
	}
	r7 := cw.steal_rational_crt_bm(s7[:12], 8, 4)
	detail.crt7_ok = r7.verdict == .Playbook_Locked_Rational && r7.degree == 3 && r7.denom == 7 && r7.coeffs[0] == 3 && r7.coeffs[1] == -1 && r7.coeffs[2] == 5

	// 2. Donor src: F_2 bit-budget control (k=16 refuses random stream)
	rng: u64 = 0x2026_1221_c0de_f001
	rs_f2: [32]u64
	for i in 0 ..< 32 { rs_f2[i] = ebp_rng_u64(&rng) & 1 }
	detail.fp_k16_refused = cw.bm_fp_solve(rs_f2[:], 2, 16).verdict != .Playbook_Locked_Fp

	// 3. Donor src: Mealy Piton Thief L* + DP counter-policy
	thief := cw.make_piton_thief_mealy()
	stolen, q_cnt, ok_m := cw.lstar_mealy_wmethod(&thief, 2)
	dp, dp_ok := cw.solve_counter_policy_dp(&stolen, 12, cw.fang_piton_reward)
	detail.mealy_states = stolen.n_states
	detail.mealy_queries = u64(q_cnt)
	detail.mealy_dp_val = dp.opt_val
	detail.mealy_ok = ok_m && stolen.n_states == 4 && dp_ok && dp.opt_val == 36

	// 4. Donor src: Order-2 Prony-TLS single damped sinusoid
	s_p2: u64 = 0x9182_7364_2026
	y2: [28]f64
	rp2 := 1.0
	for i in 0 ..< 28 {
		jit := (f64(ebp_rng_u64(&s_p2) >> 11) / f64(u64(1) << 53) - 0.5) * 0.10
		y2[i] = 10.0 * rp2 * math.cos(0.95 * f64(i) + 0.4) + jit
		rp2 *= 0.96
	}
	sp2 := cw.prony_real_order2_theft(y2[:], 6, 8.0, 0.15)
	detail.prony2_locked = sp2.verdict == .Playbook_Locked_Spectral
	detail.prony2_snr_x100 = u32(max(0.0, sp2.snr * 100.0))
	detail.prony2_rel_err_1e6 = u32(max(0.0, sp2.rel_err * 1_000_000.0))

	// 5. Donor v2 Organ I: Coupled 2-channel block rational recurrence theft
	seq2: [14][2]i128
	s0 := i128(1 << 12)
	seq2[0] = {10 * s0, 7 * s0}
	seq2[1] = {13 * s0, 11 * s0}
	for i := 2; i < 14; i += 1 {
		b1, a1 := seq2[i - 1][0], seq2[i - 1][1]
		b2, a2 := seq2[i - 2][0], seq2[i - 2][1]
		seq2[i] = {(3 * b1 - a1 + b2) / 2, (b1 + 2 * a1 - b2 + a2) / 2}
	}
	law2 := cw2.steal_coupled_2ch_block_law(seq2[:10])
	b2_hits: u8 = 0
	if law2.ok {
		detail.block2_denom = u8(law2.denom)
		detail.block2_m1 = [2][2]i16{{i16(law2.m1[0][0]), i16(law2.m1[0][1])}, {i16(law2.m1[1][0]), i16(law2.m1[1][1])}}
		detail.block2_m2 = [2][2]i16{{i16(law2.m2[0][0]), i16(law2.m2[0][1])}, {i16(law2.m2[1][0]), i16(law2.m2[1][1])}}
		for i := 10; i < 14; i += 1 {
			pb := (law2.m1[0][0] * seq2[i - 1][0] + law2.m1[0][1] * seq2[i - 1][1] + law2.m2[0][0] * seq2[i - 2][0] + law2.m2[0][1] * seq2[i - 2][1]) / law2.denom
			pa := (law2.m1[1][0] * seq2[i - 1][0] + law2.m1[1][1] * seq2[i - 1][1] + law2.m2[1][0] * seq2[i - 2][0] + law2.m2[1][1] * seq2[i - 2][1]) / law2.denom
			if pb == seq2[i][0] && pa == seq2[i][1] { b2_hits += 1 }
		}
	}
	detail.block2_pred_hits = b2_hits
	detail.block2_ok = law2.ok && law2.denom == 2 && b2_hits == 4 &&
		law2.m1[0][0] == 3 && law2.m1[0][1] == -1 && law2.m2[0][0] == 1 && law2.m2[0][1] == 0 &&
		law2.m1[1][0] == 1 && law2.m1[1][1] == 2 && law2.m2[1][0] == -1 && law2.m2[1][1] == 1

	// 6. Donor v2 Organ II: Order-4 dual-sinusoid Prony-TLS (5x5 Jacobi)
	y4: [40]f64
	s_p4: u64 = 0x2026_1221_4444
	for i in 0 ..< 40 {
		s_p4 = s_p4 * 6364136223846793005 + 1
		jit := (f64(s_p4 >> 11) / f64(u64(1) << 53) - 0.5) * 0.04
		y4[i] = 8.0 * math.pow(0.97, f64(i)) * math.cos(0.45 * f64(i) + 0.3) +
		        6.0 * math.pow(0.95, f64(i)) * math.cos(1.35 * f64(i) + 1.1) + jit
	}
	sp4 := cw2.prony_real_order4_theft(y4[:], 8, 8.0, 0.15)
	noise_fp: u32 = 0
	for _ in 0 ..< 20 {
		yn: [40]f64
		for i in 0 ..< 40 {
			s_p4 = s_p4 * 6364136223846793005 + 1
			yn[i] = (f64(s_p4 >> 11) / f64(u64(1) << 53) - 0.5) * 10.0
		}
		if cw2.prony_real_order4_theft(yn[:], 8, 8.0, 0.15).locked { noise_fp += 1 }
	}
	detail.prony4_locked = sp4.locked && sp4.snr > 20.0 && sp4.rel_err < 0.05 && noise_fp == 0
	detail.prony4_snr_x100 = u32(max(0.0, sp4.snr * 100.0))
	detail.prony4_rel_err_1e6 = u32(max(0.0, sp4.rel_err * 1_000_000.0))
	detail.prony4_noise_fp = noise_fp

	// 7. Donor v2 Organ III: Resetless Mealy Homing Sequence
	hm := cw2.synthesize_homing_sequence(&thief, 6)
	detail.homing_found = hm.found
	detail.homing_len = hm.len
	detail.homing_word = hm.word
	hm_ok := hm.found && hm.len > 0
	if hm_ok {
		sigs: [4]u64
		ends: [4]u8
		for q0 in 0 ..< 4 {
			q := u8(q0)
			sig: u64 = 0
			for i in 0 ..< int(hm.len) {
				a := hm.word[i]
				sig = sig * 17 + u64(thief.out[q][a] + 1)
				q = thief.trans[q][a]
			}
			sigs[q0] = sig
			ends[q0] = q
		}
		for i in 0 ..< 4 {
			for j := i + 1; j < 4; j += 1 {
				if sigs[i] == sigs[j] && ends[i] != ends[j] { hm_ok = false }
			}
		}
	}
	detail.homing_ok = hm_ok

	// 8. Donor v2 Organ IV: 2-Player Minimax Feint-Budget DP (F=0, 1, 2)
	m0, ok0 := cw2.solve_minimax_feint_dp(&thief, 12, 0, cw.fang_piton_reward)
	m1, ok1 := cw2.solve_minimax_feint_dp(&thief, 12, 1, cw.fang_piton_reward)
	m2, ok2 := cw2.solve_minimax_feint_dp(&thief, 12, 2, cw.fang_piton_reward)
	detail.minimax_f0 = m0.opt_val
	detail.minimax_f1 = m1.opt_val
	detail.minimax_f2 = m2.opt_val
	detail.minimax_ok = ok0 && ok1 && ok2 && m0.opt_val == 36 && m1.opt_val < m0.opt_val && m2.opt_val <= m1.opt_val

	// 9. Donor src: ocellus_abi_v2 (.Bionic_Penumbra = 8) 64 B receipt + +/-Inf & Feint/Stochastic refusals
	causal := abi.Causal_Stamp{source_epoch = 4, available_epoch = 4, origin_root = 0xAA08}
	action := abi.Probe_Action{probe_cost = 9, is_perturbing = false, consult_region_r = 0x0F}
	abi_rec, abi_ok := cw.emit_copy_wheel_receipt(1, 2, rp.verdict, rp.degree, 4, causal, action)
	detail.abi_receipt_size = u32(size_of(abi_rec))
	detail.abi_ocellus_kind = u8(abi_rec.ocellus)
	detail.abi_belnap = u8(abi_rec.belnap)
	detail.abi_witness = abi_rec.origin_and_witness
	detail.abi_receipt_ok = abi_ok && size_of(abi_rec) == 64 && abi_rec.ocellus == .Bionic_Penumbra && abi_rec.belnap == .True

	rf_feint, ok_feint := cw.emit_copy_wheel_receipt(1, 2, .Playbook_Feint_Detected, 3, 0, causal, action)
	detail.feint_refusal_ok = ok_feint && rf_feint.belnap == .Contested && rf_feint.ocellus == .Bionic_Penumbra

	rf_stoch, ok_stoch := cw.emit_copy_wheel_receipt(1, 2, .Stochastic_Or_High_Rank, 8, 0, causal, action)
	detail.stoch_refusal_ok = !ok_stoch && rf_stoch.identity == .Refused_Fail_Closed

	ri_p, oki_p := cw.emit_copy_wheel_pair_tie_check(1, math.inf_f64(1), 2, 1.0, causal, 0, action)
	ri_n, oki_n := cw.emit_copy_wheel_pair_tie_check(1, math.inf_f64(-1), 2, 1.0, causal, 0, action)
	detail.inf_pos_refused = !oki_p && ri_p.identity == .Refused_Fail_Closed
	detail.inf_neg_refused = !oki_n && ri_n.identity == .Refused_Fail_Closed

	detail.all_ok = detail.crt_ok && detail.crt7_ok && detail.fp_k16_refused && detail.mealy_ok &&
		detail.prony2_locked && detail.block2_ok && detail.prony4_locked && detail.homing_ok &&
		detail.minimax_ok && detail.abi_receipt_ok && detail.feint_refusal_ok && detail.stoch_refusal_ok &&
		detail.inf_pos_refused && detail.inf_neg_refused

	flags: u32 = 0
	if detail.crt_ok && detail.crt7_ok { flags |= EBP_FLAG_CRT_BM_OK }
	if detail.fp_k16_refused { flags |= EBP_FLAG_FP_BUDGET_OK }
	if detail.mealy_ok { flags |= EBP_FLAG_MEALY_OK }
	if detail.prony2_locked { flags |= EBP_FLAG_PRONY2_OK }
	if detail.block2_ok { flags |= EBP_FLAG_V2_BLOCK2_OK }
	if detail.prony4_locked { flags |= EBP_FLAG_V2_PRONY4_OK }
	if detail.homing_ok { flags |= EBP_FLAG_V2_HOMING_OK }
	if detail.minimax_ok { flags |= EBP_FLAG_V2_MINIMAX_OK }
	if detail.abi_receipt_ok { flags |= EBP_FLAG_ABI_RECEIPT }
	if detail.inf_pos_refused && detail.inf_neg_refused && detail.stoch_refusal_ok { flags |= EBP_FLAG_INF_REFUSAL }

	mother = ebp_make_mother(flags)
	receipt = Ebp_Receipt_64{
		magic_ver          = EBP_MAGIC,
		belnap             = EBP_BELNAP_TRUE if detail.all_ok else EBP_BELNAP_FALSE,
		ocellus_kind       = u8(abi.Ocellus_Kind.Bionic_Penumbra),
		abi_receipt_ok     = 1 if detail.abi_receipt_ok else 0,
		inf_refusal_ok     = 1 if (detail.inf_pos_refused && detail.inf_neg_refused) else 0,
		crt_deg            = detail.crt_deg,
		crt_denom          = detail.crt_denom,
		crt_pred_hits      = detail.crt_pred_hits,
		crt7_ok            = 1 if detail.crt7_ok else 0,
		mealy_states       = detail.mealy_states,
		mealy_dp_val       = i16(detail.mealy_dp_val),
		block2_denom       = detail.block2_denom,
		block2_pred_hits   = detail.block2_pred_hits,
		homing_len         = detail.homing_len,
		homing_ok          = 1 if detail.homing_ok else 0,
		abi_receipt_size   = u8(detail.abi_receipt_size),
		prony4_snr_x100    = detail.prony4_snr_x100,
		prony4_rel_err_1e6 = detail.prony4_rel_err_1e6,
		prony4_locked      = 1 if detail.prony4_locked else 0,
		prony2_locked      = 1 if detail.prony2_locked else 0,
		feint_refusal_ok   = 1 if detail.feint_refusal_ok else 0,
		fp_k16_refused     = 1 if detail.fp_k16_refused else 0,
		minimax_f0         = i32(detail.minimax_f0),
		minimax_f1         = i32(detail.minimax_f1),
		minimax_f2         = i32(detail.minimax_f2),
	}
	raw_r := ([^]u8)(&receipt)[:64]
	receipt.checksum_crc32 = ebp_crc32_bytes(raw_r[:48])

	hw: u32 = 0
	for i in 0 ..< min(int(hm.len), 4) { hw |= u32(hm.word[i]) << uint(i * 8) }
	state = Ebp_State_64{
		step_clk           = 40,
		abi_origin_witness = abi_rec.origin_and_witness,
		mealy_queries      = detail.mealy_queries,
		flags              = flags,
		prony2_snr_x100    = detail.prony2_snr_x100,
		prony2_rel_err_1e6 = detail.prony2_rel_err_1e6,
		homing_word_packed = hw,
		block2_m1_00       = detail.block2_m1[0][0],
		block2_m1_01       = detail.block2_m1[0][1],
		block2_m1_10       = detail.block2_m1[1][0],
		block2_m1_11       = detail.block2_m1[1][1],
	}

	snap = [8]u64{
		abi_rec.origin_and_witness,
		detail.mealy_queries,
		u64(detail.prony4_snr_x100),
		u64(detail.prony4_rel_err_1e6),
		u64(detail.homing_len) | (u64(hw) << 8),
		u64(u32(detail.minimax_f0)) | (u64(u32(detail.minimax_f1)) << 32),
		u64(u32(detail.minimax_f2)),
		u64(detail.crt_pred_hits) | (u64(detail.block2_pred_hits) << 8),
	}
	return
}
