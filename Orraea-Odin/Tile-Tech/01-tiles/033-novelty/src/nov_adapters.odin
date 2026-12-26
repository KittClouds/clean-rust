package novelty

// ============================================================================
// Enthusiastic Seeker of Novelty — NOVELTY-CHASSIS-a001 Real Organ Adapters
// Direct typed bindings to all 25 non-Ocelli organs via -collection:root.
// Zero floats, zero stubs, zero warm-path heap leaks.
// ============================================================================

import da   "root:dendrite_axon/src"
import vt   "root:vitalis/src"
import mn   "root:mnemosyne-bc01/src"
import cbwa "root:cbwa-v2/src"

import pwt  "root:phase-warper-tile/src"
import bnd  "root:boundary/src"
import syn  "root:synapse/src"
import act  "root:act/src"
import attn "root:attention/src"
import chr  "root:chronocyte/src"
import gw2  "root:glasswing-tempest-a002/src"
import cs   "root:chronospindle/src"
import rs   "root:reality-sigma/src"
import crd  "root:credit/src"
import am   "root:aether_mnemosyne/src"
import holo "root:holo/src"
import pw   "root:phantomwing/src"
import sp   "root:spectre/src"
import dcl  "root:docalc/src"
import frg  "root:forage/src"
import cb   "root:crossbar/src"
import hm   "root:homeostasis/src"
import hpr  "root:hepar/src"
import pr   "root:prism/src"
import blm  "root:bolmo_zf/src"

Adapter_Call_Result :: struct {
	ok:             bool,
	refused:        bool,
	observed_bytes: u32,
	out_hash:       u64,
	val_a:          i64,
	val_b:          i64,
	impl_used:      u8,
}

@(private)
nov_put_u64_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 {
		dst[off + i] = u8(v >> uint(i * 8))
	}
}

@(private)
nov_fill_digest_32 :: proc "contextless" (seed: u64, salt: u64) -> (out: [32]u8) {
	s := seed ~ salt
	for i in 0 ..< 4 {
		w := nov_sm64(&s)
		nov_put_u64_le(out[:], i * 8, w)
	}
	return out
}

// ============================================================================
// 4 Fixed-Service Adapters (0..3)
// ============================================================================

@(private)
nov_adapter_dendrite_axon :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	base := u32(input_tag & 0xFFFF) + 10
	win := da.Axon_Window_16{base_seq = base}
	res.observed_bytes = u32(size_of(da.Axon_Window_16) + size_of(da.Axon_Lineage_16) + 32)

	if corrupt {
		r0 := da.da_win_put(&win, base)
		r_dup := da.da_win_put(&win, base)
		r_oow := da.da_win_put(&win, base + 200)
		if r0 == .Accept && r_dup == .Duplicate && r_oow == .Retry {
			res.ok = false
			res.refused = true
			res.val_a = i64(r_dup)
			res.val_b = i64(r_oow)
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(r_dup) | (u64(r_oow) << 8))
			return res
		}
		res.ok = false
		res.refused = false
		return res
	}

	r0 := da.da_win_put(&win, base)
	step := u32(2) if alt else u32(1)
	r1 := da.da_win_put(&win, base + step)
	l0 := da.da_lin_from_root(u32((input_tag & 31) + (7 if alt else 1)))
	l1 := da.da_lin_from_root(u32((input_tag & 31) + 3))
	lm := da.da_lin_merge(l0, l1)

	basis: da.DA_GS_Basis
	p0: [16]i8
	p1: [16]i8
	for i in 0 ..< 16 {
		b0 := ((input_tag >> uint(i)) & 1) != 0
		p0[i] = 1 if b0 else -1
		if alt {
			p1[i] = 1 if (i & 1) == 0 else -1
		} else {
			p1[i] = 1 if i < 10 else -1
		}
	}
	gs0 := da.da_gs_add_i128(&basis, p0[:], 16)
	gs1 := da.da_gs_add_i128(&basis, p1[:], 16)

	if r0 != .Accept || r1 != .Accept || !gs0 || !gs1 {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(win.base_seq))
	h = nov_mix64(h, win.bitmap_u64)
	h = nov_mix64(h, lm.root_mask)
	h = nov_mix64(h, u64(lm.hops) | (u64(lm.flags) << 16))
	h = nov_mix64(h, u64(basis.norm[0]))
	h = nov_mix64(h, u64(basis.norm[1]))
	h = nov_mix64(h, u64(basis.q[1][0]))

	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(win.base_seq)
	res.val_b = i64(basis.norm[1])
	return res
}

@(private)
nov_adapter_vitalis :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	tr: vt.Vitalis_Treasury_64
	reg: vt.Vitalis_Regulator_64
	res.observed_bytes = u32(size_of(vt.Vitalis_Treasury_64) + size_of(vt.Vitalis_Regulator_64))

	amt_v := i32(100 + (input_tag & 63) + (19 if alt else 0))
	amt_l := i32(50 + ((input_tag >> 4) & 31) + (11 if alt else 0))
	vt.vt_mint(&tr, vt.VT_CUR_VITA, amt_v)
	vt.vt_mint(&tr, vt.VT_CUR_LUX, amt_l)
	vt.vt_retire_excess(&tr, vt.VT_CUR_VITA, 80)

	op_id := u32((input_tag & 0xFFFF) + (2 if alt else 1))
	first_dup := vt.vt_win_seen_or_mark(&tr, &reg, op_id)

	if corrupt {
		replay_dup := vt.vt_win_seen_or_mark(&tr, &reg, op_id)
		tr.avail[0] += 7
		cons_bad := vt.vt_check_conservation(&tr)
		if replay_dup && !cons_bad {
			res.ok = false
			res.refused = true
			res.val_a = 1
			res.val_b = 0
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(op_id))
			return res
		}
		res.ok = false
		res.refused = false
		return res
	}

	cons_ok := vt.vt_check_conservation(&tr)
	if !cons_ok || first_dup {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(tr.avail[0]) | (u64(tr.avail[1]) << 32))
	h = nov_mix64(h, u64(tr.consumed[0]) | (u64(tr.issued[0]) << 32))
	h = nov_mix64(h, tr.win_mask_lo)
	h = nov_mix64(h, u64(reg.win_base))

	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(tr.avail[0] + tr.avail[1])
	res.val_b = i64(tr.consumed[0])
	return res
}

@(private)
nov_adapter_mnemosyne :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	rec: mn.A006_V2_Record
	rec.seq = 100 + (input_tag & 0xFF) + (33 if alt else 0)
	rec.kind = mn.A006_V2_KIND_RETRACTION
	rec.flags = 0
	rec.stratum_id = u16(1 + (input_tag & 7))
	rec.cluster_id = u16(2 if alt else 1)
	rec.body_len = 8
	target_seq := rec.seq - (9 if alt else 5)
	nov_put_u64_le(rec.body[:], 0, target_seq)

	buf: [64]u8
	n, enc_st := mn.a006_v2_encode_record(&rec, buf[:])
	res.observed_bytes = u32(n) if n > 0 else u32(mn.A006_V2_RECORD_HEADER_BYTES)

	if corrupt {
		_, _, dec_bad := mn.a006_v2_decode_record(buf[:10])
		_, rat_bad := mn.rat_make(u128(rec.seq), 0)
		if dec_bad != .Ok && rat_bad == .Zero_Denominator {
			res.ok = false
			res.refused = true
			res.val_a = i64(dec_bad)
			res.val_b = i64(rat_bad)
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(dec_bad) | (u64(rat_bad) << 8))
			return res
		}
		res.ok = false
		res.refused = false
		return res
	}

	if enc_st != .Ok {
		res.ok = false
		res.refused = true
		return res
	}

	dec, dn, dec_st := mn.a006_v2_decode_record(buf[:n])
	rat, rat_st := mn.rat_make(u128(dec.seq), u128(7 if alt else 5))
	if dec_st != .Ok || dn != n || dec.seq != rec.seq || rat_st != .Ok {
		res.ok = false
		res.refused = true
		return res
	}

	h := nov_fnv1a_bytes(buf[:n])
	h = nov_mix64(h, u64(rat.num))
	h = nov_mix64(h, u64(rat.den))

	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(dec.seq)
	res.val_b = i64(rat.num)
	return res
}

@(private)
nov_adapter_cbwa :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	salt := u64(0xB105_F00D) if alt else u64(0x1357_2468)
	contract := cbwa.Continuation_Contract{
		gen_id                       = 1 + (input_tag & 0xFF) + (11 if alt else 0),
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 100 if alt else 50,
		event_count                  = 42 + (7 if alt else 0),
		max_causal_height            = 6 if alt else 4,
		live_root_count              = 3,
		active_law_count             = 5,
		model_summary_digest         = nov_fill_digest_32(input_tag, salt ~ 1),
		proof_frontier_digest        = nov_fill_digest_32(input_tag, salt ~ 2),
		generation_state_digest      = nov_fill_digest_32(input_tag, salt ~ 3),
		declared_menu_digest         = nov_fill_digest_32(input_tag, salt ~ 4),
		cold_history_digest          = nov_fill_digest_32(input_tag, salt ~ 5),
	}

	zero_parent: [32]u8
	sealed, sv := cbwa.seal_generation_envelope(contract, 0, zero_parent)
	res.observed_bytes = u32(cbwa.SEALED_GEN_ENVELOPE_BYTES)

	if sv != .Ok {
		res.ok = false
		res.refused = true
		return res
	}

	if corrupt {
		tampered := sealed
		tampered.envelope_digest[0] ~= 0xFF
		vv_tamper := cbwa.verify_gen_chain_handoff(&tampered, .Revision_Capable_Crystal, 0, zero_parent)
		vv_parent := cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 99, zero_parent)
		if vv_tamper == .Digest_Mismatch && vv_parent == .Broken_Gen_Chain {
			res.ok = false
			res.refused = true
			res.val_a = i64(vv_tamper)
			res.val_b = i64(vv_parent)
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(vv_tamper) | (u64(vv_parent) << 8))
			return res
		}
		res.ok = false
		res.refused = false
		return res
	}

	vv := cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero_parent)
	if vv != .Ok {
		res.ok = false
		res.refused = true
		return res
	}

	h := nov_fnv1a_bytes(sealed.envelope_digest[:])
	h = nov_mix64(h, nov_fnv1a_bytes(sealed.frontier_summary_digest[:]))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(sealed.gen_id)
	res.val_b = i64(sealed.event_count)
	return res
}

// ============================================================================
// 21 Non-Ocelli Socket Adapters (Sock_Id 1..21)
// ============================================================================

@(private)
nov_adapter_phase_warper :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	models := pwt.pwt_build_sturmian_models()
	res.observed_bytes = u32(size_of(pwt.Warp_Bus_Frame_64) + size_of(pwt.GF2_Gauge_56))

	base_t := u64(100) + (input_tag & 31)
	step := u64(5) if alt else u64(3)
	t_arr: [8]u64
	t_src: [8]i64
	for i in 0 ..< 8 {
		t_arr[i] = base_t + u64(i) * step
		t_src[i] = i64(base_t + u64(i) * step)
	}
	if corrupt {
		// Backwards source timestamp triggers Clock_Fault
		t_src[3] = t_src[2] - 5
	}

	ft := pwt.pwt_normalize(&models, t_arr[:], t_src[:])
	if ft.mode == .Clock_Fault {
		res.ok = false
		res.refused = true
		res.val_a = i64(ft.mode)
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(ft.mode))
		return res
	}
	if corrupt {
		res.ok = false
		res.refused = false
		return res
	}

	swap_mask := u8(0x05) if alt else u8(0x03)
	gauge := pwt.pwt_gf2_make_swap_involution(8, swap_mask, u8(input_tag & 0xFF), 1, 1)
	if gauge.is_invol != 1 {
		res.ok = false
		res.refused = true
		return res
	}

	raw_toks := [4]u16{10, 20, 10, 35 if alt else 25}
	canon: [4]u16
	_ = pwt.pwt_canonicalize_ofa(raw_toks[:], canon[:])
	fr := pwt.pwt_emit_bus_frame(canon[:], &ft, &gauge, 1, t_arr[7], t_arr[7] + 10, .None, true, true)
	gx := pwt.pwt_gf2_apply(&gauge, u8((input_tag & 0xFF) ~ (0x5A if alt else 0x3C)))

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, fr.t_min)
	h = nov_mix64(h, fr.t_max)
	h = nov_mix64(h, u64(fr.delta_t))
	h = nov_mix64(h, u64(gx) | (u64(fr.clock_mode) << 8))

	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(fr.t_min)
	res.val_b = i64(gx)
	return res
}

@(private)
nov_adapter_boundary :: proc(input_tag: u64, alt: bool, corrupt: bool, impl_sel: u8) -> (res: Adapter_Call_Result) {
	if impl_sel == 1 {
		// Challenger implementation: IO3 exact integer probability & tail-mass certification
		res.impl_used = 1
		res.observed_bytes = u32(size_of(bnd.Bnd_Block_Weight) + 16)
		if corrupt {
			adm := bnd.bnd_tail_mass_admitted(10, 100000, 1, 100)
			res.ok = false
			res.refused = !adm
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, 0xB013)
			return res
		}
		gap := u64(((input_tag & 15) + (9 if alt else 3)) << 13)
		w16 := bnd.bnd_exp2_neg_q16(gap)
		w32 := bnd.bnd_exp2_neg_q32(gap)
		blk := bnd.bnd_exp2_neg_block(gap)
		adm := bnd.bnd_tail_mass_admitted(u128(w32), u128(100), 1, 16)
		if !adm || w32 == 0 {
			res.ok = false
			res.refused = true
			return res
		}
		h := NOV_TRACE_HASH_SEED
		h = nov_mix64(h, u64(w16))
		h = nov_mix64(h, w32)
		h = nov_mix64(h, u64(blk.mantissa) | (u64(blk.exp_shift) << 32))
		res.ok = true
		res.refused = false
		res.out_hash = h
		res.val_a = i64(w16)
		res.val_b = i64(blk.exp_shift)
		return res
	}

	// Primary implementation: IO1 Kerdock generator + IO4 bit-sliced certified search
	res.impl_used = 0
	res.observed_bytes = u32(size_of(bnd.Bnd_Kerdock_Gen) + size_of(bnd.Bnd_Vec))
	gen := bnd.bnd_kerdock_build_gen()
	coset := u32((input_tag & 31) + (5 if alt else 1))
	walsh := u32(((input_tag >> 4) & 63) + (11 if alt else 2))
	cw := bnd.bnd_kerdock_codeword(&gen, bnd.bnd_addr_pack(coset, walsh))

	if corrupt {
		bad_member := cw
		bad_member[0] ~= 1
		members := [1]bnd.Bnd_Vec{bad_member}
		meta := bnd.Bnd_Cluster_Meta{
			centroid  = cw,
			radius    = 0,
			n_members = 1,
		}
		valid := bnd.bnd_verify_cluster_meta(&meta, members[:])
		res.ok = false
		res.refused = !valid
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, 0xB010)
		return res
	}

	y: [bnd.BND_DIM]i32
	s := input_tag ~ (0x7777 if alt else 0x1111)
	for j in 0 ..< bnd.BND_DIM {
		v := i32(nov_sm64(&s) & 31) - 15
		y[j] = v
	}
	qp := bnd.bnd_prepare_query(&y)
	sc_bp := bnd.bnd_score_bitsliced_1024(&qp, cw)
	sc_ref := bnd.bnd_score_scalar_1024(&y, cw)
	if sc_bp != sc_ref {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, cw[0])
	h = nov_mix64(h, cw[15])
	h = nov_mix64(h, u64(sc_bp))
	h = nov_mix64(h, u64(qp.w_bits))

	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = sc_bp
	res.val_b = i64(qp.w_bits)
	return res
}

@(private)
nov_adapter_synapse :: proc(input_tag: u64, alt: bool, corrupt: bool, impl_sel: u8) -> (res: Adapter_Call_Result) {
	w: [64]i8
	x: [64]i8
	s := input_tag ~ (0x5A5A if alt else 0x1234)
	for i in 0 ..< 64 {
		r := nov_sm64(&s)
		w[i] = i8(int(r % 3) - 1)
		x[i] = i8(int((r >> 8) & 15) - 7)
	}
	wp: [1]u64
	wn: [1]u64
	syn.syn_dual_encode_row(w[:], wp[:], wn[:])

	if corrupt {
		wp[0] |= 1
		wn[0] |= 1
		w_dec: [64]i8
		dec_ok := syn.syn_dual_decode_row(wp[:], wn[:], w_dec[:])
		res.impl_used = impl_sel
		res.observed_bytes = 128
		res.ok = false
		res.refused = !dec_ok
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(impl_sel) | 0x5100)
		return res
	}

	x_planes: [8]u64
	syn.syn_encode_twos_comp_planes(x[:], 8, 1, x_planes[:])

	if impl_sel == 1 {
		// Challenger implementation: syn_cert active-mask interval & certified Top-k
		res.impl_used = 1
		res.observed_bytes = u32(size_of(syn.Synapse_Interval_16) + 64)
		act_mask: [1]u64
		syn.syn_build_active_mask(x_planes[:], 8, 1, act_mask[:])
		np, nn := syn.syn_count_pn(wp[:], wn[:], act_mask[:], true)
		top_acc := syn.syn_mac_dual_bp_i64(wp[:], wn[:], x_planes[:], 8, 1)
		iv := syn.syn_interval_from_acc(top_acc, 2, np, nn)
		top_buf: [2]syn.SYN_Score_Idx
		cnt := 0
		syn.syn_topk_insert(top_buf[:], &cnt, 2, iv.hi, 0)
		syn.syn_topk_insert(top_buf[:], &cnt, 2, iv.lo, 1)
		if cnt != 2 || iv.lo > iv.hi {
			res.ok = false
			res.refused = true
			return res
		}
		h := NOV_TRACE_HASH_SEED
		h = nov_mix64(h, 0x5101)
		h = nov_mix64(h, u64(iv.lo))
		h = nov_mix64(h, u64(iv.hi))
		h = nov_mix64(h, u64(np) | (u64(nn) << 32))
		res.ok = true
		res.refused = false
		res.out_hash = h
		res.val_a = iv.lo
		res.val_b = iv.hi
		return res
	}

	// Primary implementation: syn_arith exact dual-bitplane POPCNT MAC
	res.impl_used = 0
	res.observed_bytes = u32(size_of(w) + size_of(x))
	mac_bp := syn.syn_mac_dual_bp_i64(wp[:], wn[:], x_planes[:], 8, 1)
	mac_ref := syn.syn_mac_scalar_i64(w[:], x[:])
	if mac_bp != mac_ref {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(mac_bp))
	h = nov_mix64(h, wp[0])
	h = nov_mix64(h, wn[0])

	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = mac_bp
	res.val_b = i64(wp[0] ~ wn[0])
	return res
}

@(private)
nov_adapter_act :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	tbl := act.act_make_pwl_from_knots(act.ACT_SILU_KNOTS_PASS2)
	res.observed_bytes = u32(size_of(act.Act_PWL_Table_32) + size_of(act.Act_Interval_16))

	x := i16(128 + i32(input_tag & 255) + (192 if alt else 0))
	if corrupt {
		bad_tbl := tbl
		bad_tbl.base[1] ~= 0xFF
		y_bad := act.act_pwl_q8(x, &bad_tbl, act.ACT_SILU_BS, act.ACT_SILU_QS)
		y_ref := act.act_pwl_scalar_ref(x, &act.ACT_SILU_KNOTS_PASS2, act.ACT_SILU_BS, act.ACT_SILU_QS)
		if y_bad != y_ref {
			res.ok = false
			res.refused = true
			res.val_a = y_bad
			res.val_b = y_ref
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(y_bad ~ y_ref))
			return res
		}
		res.ok = false
		res.refused = false
		return res
	}

	y_pwl := act.act_pwl_q8(x, &tbl, act.ACT_SILU_BS, act.ACT_SILU_QS)
	y_ref := act.act_pwl_scalar_ref(x, &act.ACT_SILU_KNOTS_PASS2, act.ACT_SILU_BS, act.ACT_SILU_QS)
	y_relu := act.act_relu_q8(x)
	pb := act.act_product_bound({lo = y_pwl - 8, hi = y_pwl + 8}, {lo = -16, hi = 32})
	if y_pwl != y_ref || pb.lo > pb.hi {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(y_pwl))
	h = nov_mix64(h, u64(y_relu))
	h = nov_mix64(h, u64(pb.lo))
	h = nov_mix64(h, u64(pb.hi))

	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = y_pwl
	res.val_b = pb.hi - pb.lo
	return res
}

@(private)
nov_adapter_attention :: proc(input_tag: u64, alt: bool, corrupt: bool, impl_sel: u8) -> (res: Adapter_Call_Result) {
	if impl_sel == 1 {
		// Challenger implementation: attn_bca plain parity + GDA2 recurrent step (zero leaks!)
		res.impl_used = 1
		res.observed_bytes = 128

		S: [4]i64
		e_buf: [2]i64
		r_buf: [2]i64
		z_buf: [2]i64
		out_buf: [2]i64
		q2 := [2]i64{attn.ATTN_Q20_ONE >> 1, attn.ATTN_Q20_ONE >> 2}
		k2 := [2]i64{attn.ATTN_Q20_ONE >> 1, attn.ATTN_Q20_ONE >> 1}
		v2 := [2]i64{
			i64(250000 + ((input_tag & 255) << 8) + (120000 if alt else 0)),
			i64(180000 + ((input_tag & 127) << 8)),
		}
		al2 := [2]i64{attn.ATTN_Q20_ONE >> 1, attn.ATTN_Q20_ONE >> 1}
		b2 := [2]i64{attn.ATTN_Q20_ONE >> 2, attn.ATTN_Q20_ONE >> 2}
		w2 := [2]i64{attn.ATTN_Q20_ONE, attn.ATTN_Q20_ONE}

		if corrupt {
			S[0] = 0x3FFF_FFFF_FFFF_FF00
			k2[0] = attn.ATTN_Q20_ONE
			v2[0] = attn.ATTN_Q20_ONE << 10
			al2[0] = attn.ATTN_Q20_ONE
			b2[0] = 0
			ov := attn.attn_gda2_step_q20(S[:], 2, 2, {q = q2[:], k = k2[:], v = v2[:], alpha = al2[:], b = b2[:], w = w2[:]}, e_buf[:], r_buf[:], z_buf[:], out_buf[:])
			res.ok = false
			res.refused = ov
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, 0xA701)
			return res
		}

		// Small exact BCA plain causal folding parity (allocates temp slices and frees via defer delete)
		q_seq := [8]i64{1, 2, 3, -1, 2, 1, -2, 3}
		k_seq := [8]i64{2, -1, 1, 2, -1, 3, 2, 1}
		a_seq := [8]i64{1, 0, 2, 1, 1, -1, 0, 2}
		b_seq := [8]i64{1, 1, -1, 2, 2, 0, 1, -1}
		c_seq := [8]i64{2, 1, 1, -1, 0, 2, 1, 1}
		B_mat := [4]i64{1, 0, 0, 1}
		eta := i64(2) if alt else i64(1)
		mm, checks := attn.attn_bca_plain_parity(4, 2, 2, 2, q_seq[:], k_seq[:], a_seq[:], b_seq[:], c_seq[:], B_mat[:], eta, 0)
		ov := attn.attn_gda2_step_q20(S[:], 2, 2, {q = q2[:], k = k2[:], v = v2[:], alpha = al2[:], b = b2[:], w = w2[:]}, e_buf[:], r_buf[:], z_buf[:], out_buf[:])
		if mm != 0 || checks == 0 || ov {
			res.ok = false
			res.refused = true
			return res
		}

		h := NOV_TRACE_HASH_SEED
		h = nov_mix64(h, 0xBCA1)
		h = nov_mix64(h, u64(checks))
		h = nov_mix64(h, u64(out_buf[0]))
		h = nov_mix64(h, u64(out_buf[1]))
		h = nov_mix64(h, u64(S[0]))
		res.ok = true
		res.refused = false
		res.out_hash = h
		res.val_a = out_buf[0]
		res.val_b = i64(checks)
		return res
	}

	// Primary implementation: attn_std_ratio standard integer softmax
	res.impl_used = 0
	raw_scores := [4]i64{
		i64(10 + (input_tag & 7)),
		i64(24 + (14 if alt else 0)),
		i64(16),
		i64(8 + ((input_tag >> 3) & 7)),
	}
	v_q12 := [4]i64{1024, 4096 if alt else 2048, 3072, 512}
	mask := [1]u64{0} if corrupt else [1]u64{0xF}
	res.observed_bytes = u32(size_of(raw_scores) + size_of(v_q12) + size_of(attn.Attn_Std_Result))

	r := attn.attn_standard_dense_ref(raw_scores[:], v_q12[:], mask[:], attn.ATTN_Q20_ONE, 4, .LUT16, false)
	if r.status != .OK {
		res.ok = false
		res.refused = (r.status == .ALL_MASKED || r.status == .INVALID_INPUT || r.status == .OVERFLOW_GUARD)
		res.val_a = i64(r.status)
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(r.status))
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(r.out_q12))
	h = nov_mix64(h, u64(r.max_score_q20))
	h = nov_mix64(h, u64(r.active_count))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = r.out_q12
	res.val_b = r.max_score_q20
	return res
}

@(private)
nov_adapter_chronocyte :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	va: [64]i32
	vb: [64]i32
	for i in 0 ..< 64 {
		va[i] = i32((int(input_tag) + i * 3) & 63) - 20
		vb[i] = i32((i * (5 if alt else 2) + 7) & 31) - 10
	}
	pa: [chr.CHR_K]u64
	pb: [chr.CHR_K]u64
	out_bk: [chr.CHR_K]u64
	out_ks: [chr.CHR_K]u64
	chr.chr_encode_lanes(va, pa[:])
	chr.chr_encode_lanes(vb, pb[:])
	c_bk := chr.chr_add_bk(pa[:], pb[:], out_bk[:])
	c_ks := chr.chr_add_ks(pa[:], pb[:], out_ks[:])
	res.observed_bytes = u32(size_of(pa) + size_of(pb))

	if corrupt {
		out_ks[0] ~= 1
	}

	dec_bk := chr.chr_decode_signed(out_bk[:])
	dec_ks := chr.chr_decode_signed(out_ks[:])
	parity_ok := (c_bk == c_ks)
	for i in 0 ..< 64 {
		if dec_bk[i] != dec_ks[i] {
			parity_ok = false
			break
		}
	}
	if !parity_ok {
		res.ok = false
		res.refused = true
		res.val_a = i64(dec_bk[0])
		res.val_b = i64(dec_ks[0])
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(dec_bk[0] ~ dec_ks[0]))
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, out_bk[0])
	h = nov_mix64(h, out_bk[1])
	h = nov_mix64(h, c_bk)
	h = nov_mix64(h, u64(dec_bk[0]) | (u64(dec_bk[15]) << 32))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(dec_bk[0])
	res.val_b = i64(dec_bk[15])
	return res
}

@(private)
nov_adapter_glasswing :: proc(input_tag: u64, alt: bool, corrupt: bool, impl_sel: u8) -> (res: Adapter_Call_Result) {
	if impl_sel == 1 {
		// Challenger implementation: gw_cocrystal_v2 PlaneV2 learn/score/predict
		res.impl_used = 1
		plane: gw2.GW_PlaneV2
		x: [gw2.GW_D]i8
		s := input_tag ~ (0xCAFE if alt else 0xBEEF)
		for j in 0 ..< gw2.GW_D {
			x[j] = 1 if (nov_sm64(&s) & 1) != 0 else -1
		}
		res.observed_bytes = u32(size_of(gw2.GW_PlaneV2) + size_of(x))

		target := 1 if alt else 0
		gw2.gw_pv2_learn(&plane, &x, target)
		gw2.gw_pv2_learn(&plane, &x, target)
		sc := gw2.gw_pv2_score(&plane, &x)
		pred := gw2.gw_pv2_predict(&plane, &x)

		if corrupt {
			g: gw2.GW_Cusum_Gate
			gw2.gw_cusum_init(&g, 512, 4096, 0)
			alarm := false
			for t in 0 ..< 8 {
				if gw2.gw_cusum_step(&g, 32, 0, t) {
					alarm = true
				}
			}
			res.ok = false
			res.refused = alarm
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, 0x6001)
			return res
		}

		if pred != target {
			res.ok = false
			res.refused = true
			return res
		}
		h := NOV_TRACE_HASH_SEED
		h = nov_mix64(h, 0x6201)
		h = nov_mix64(h, u64(sc))
		h = nov_mix64(h, u64(pred))
		h = nov_mix64(h, u64(plane.w[0]) | (u64(plane.w[1]) << 16))
		res.ok = true
		res.refused = false
		res.out_hash = h
		res.val_a = i64(sc)
		res.val_b = i64(pred)
		return res
	}

	// Primary implementation: gw_cusum Two-Speed CUSUM + gw_learners MiniHist
	res.impl_used = 0
	tsc: gw2.GW_Two_Speed_Cusum
	gw2.gw_tsc_init(&tsc, 256)
	mh := gw2.GW_MiniHist{a = 0, b = 1, c = 2}
	res.observed_bytes = u32(size_of(gw2.GW_Two_Speed_Cusum) + size_of(gw2.GW_MiniHist))

	if corrupt {
		alarm := false
		lane: u8 = 0
		for t in 0 ..< 8 {
			al, ln := gw2.gw_tsc_step(&tsc, 32, 0, t)
			if al {
				alarm = true
				lane = ln
			}
		}
		res.ok = false
		res.refused = alarm
		res.val_a = i64(lane)
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(lane) | 0x6000)
		return res
	}

	err_val := 1 if alt else 0
	alarm, _ := gw2.gw_tsc_step(&tsc, err_val, 4, 0)
	rk := gw2.gw_mh_key(&mh, u32(input_tag & 7))
	sym := 2 if alt else 1
	gw2.gw_mh_set_sym(&mh, rk, sym)
	got := gw2.gw_mh_get_sym(&mh, rk)
	if alarm || got != sym {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(tsc.fast.mu_q8))
	h = nov_mix64(h, u64(mh.rows))
	h = nov_mix64(h, u64(got))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(tsc.fast.mu_q8)
	res.val_b = i64(got)
	return res
}

@(private)
nov_adapter_chronospindle :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	res.observed_bytes = u32(size_of(cs.CS_Echo) + size_of(cs.CS_Continuance))

	if corrupt {
		// Unsatisfiable GF(2) linear system -> certified dual refusal
		rows := [2]u64{0b11, 0b11}
		rhs := [2]u8{0, 1}
		sat, dual_mask, valid_cert := cs.cs_f2_solve_or_dual(rows[:], rhs[:])
		if !sat && valid_cert {
			res.ok = false
			res.refused = true
			res.val_a = i64(dual_mask)
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, dual_mask)
			return res
		}
		res.ok = false
		res.refused = false
		return res
	}

	echo: cs.CS_Echo
	cs.cs_echo_reset(&echo)
	s := input_tag | 1
	prev1: u16 = 0x55AA
	prev2: u16 = 0x33CC
	for t in 0 ..< 8 {
		x := u16(nov_sm64(&s) & 0xFFFF)
		ref_w := prev2 if alt else prev1
		y: i8 = 1 if ((x ~ ref_w) & 1) != 0 else -1
		cs.cs_echo_push(&echo, x, y)
		prev2 = prev1
		prev1 = x
		_ = t
	}
	best_tau, best_en, _ := cs.cs_echo_select_lag(&echo)

	cont: cs.CS_Continuance
	cs.cs_continuance_reset(&cont)
	tier, dj1, dj2 := cs.cs_continuance_evaluate_tiers(&cont, 50 if alt else 30, 5, 1, 2)
	if best_tau < 1 || best_en <= 0 {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(best_tau))
	h = nov_mix64(h, u64(best_en))
	h = nov_mix64(h, u64(tier))
	h = nov_mix64(h, u64(dj1) | (u64(dj2) << 32))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = best_en
	res.val_b = i64(tier)
	return res
}

@(private)
nov_adapter_reality_sigma :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	res_w: [rs.SIGMA_WIRES]u16
	words: [16]u32
	res.observed_bytes = u32(size_of(words) + size_of(res_w))

	if corrupt {
		credit: i32 = 0
		clocks: u64 = 0
		ok_bud := rs.sigma_charge_budget(.Bounded, &credit, 16, &clocks)
		res.ok = false
		res.refused = !ok_bud
		res.val_a = i64(credit)
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(credit))
		return res
	}

	x := u32(0xA5A5_1234 ~ (input_tag & 0xFFFF_FFFF) ~ (0x0F0F_0F0F if alt else 0))
	for i in 0 ..< 16 {
		words[i] = rs.sigma_sense_carry_mod32(x, alt, &res_w)
	}
	out_w, exp, dis := rs.sigma_integrate_from_words(words[:], .Bounded, 16, u32(input_tag), alt)
	credit: i32 = 16
	clocks: u64 = 0
	ok_bud := rs.sigma_charge_budget(.Bounded, &credit, exp, &clocks)
	if !ok_bud {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(out_w))
	h = nov_mix64(h, u64(exp) | (u64(dis) << 8))
	h = nov_mix64(h, u64(credit))
	h = nov_mix64(h, clocks)
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(out_w)
	res.val_b = i64(credit)
	return res
}

@(private)
nov_adapter_credit :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	pred := input_tag ~ u64(0x5555_AAAA_1111_2222)
	actual := pred ~ (u64(0x00FF_000F) if alt else u64(0x0000_00F0))
	vec := [8]i32{16, -24, 32, -8, i32((input_tag & 31) + (19 if alt else 5)), 12, -20, 28}
	norm_out: [8]i32
	res.observed_bytes = u32(size_of(vec) + size_of(norm_out) + 24)

	if corrupt {
		zvec: [8]i32
		cnt, _, _ := crd.crd_bitplane_surprise(pred, actual, 0)
		crd.crd_rmsnorm_unit_q6(zvec[:], 3, norm_out[:])
		all_zero := true
		for v in norm_out {
			if v != 0 {
				all_zero = false
			}
		}
		if cnt == 0 && all_zero {
			res.ok = false
			res.refused = true
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, 0xC100)
			return res
		}
		res.ok = false
		res.refused = false
		return res
	}

	cnt, ep, en := crd.crd_bitplane_surprise(pred, actual, 0xFFFF_FFFF_FFFF_FFFF)
	crd.crd_rmsnorm_unit_q6(vec[:], 3, norm_out[:])
	nw, nm := crd.crd_update_ternary_v2(0, 2, i32(cnt), 4, 4, 1, 15, u32(input_tag))
	if cnt <= 0 {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(cnt))
	h = nov_mix64(h, ep)
	h = nov_mix64(h, en)
	h = nov_mix64(h, u64(norm_out[0]) | (u64(norm_out[4]) << 32))
	h = nov_mix64(h, u64(u8(nw)) | (u64(u8(nm)) << 8))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(cnt)
	res.val_b = i64(norm_out[4])
	return res
}

@(private)
nov_adapter_aether :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	reg: am.Aether_Region_64
	reg.n_qubits = 3
	reg.p2_norm = 0
	reg.amp[0] = 1
	spec: [am.AM_D]i64
	res.observed_bytes = u32(size_of(am.Aether_Region_64) + size_of(spec))

	ok1 := am.am_apply_gate(&reg, am.am_enc_1q(am.AM_G_H, 0))
	ok2 := am.am_apply_gate(&reg, am.am_enc_cx(0, 1))
	ok3 := am.am_apply_gate(&reg, am.am_enc_1q(am.AM_G_Z, 1)) if alt else am.am_apply_gate(&reg, am.am_enc_1q(am.AM_G_X, 2))

	if corrupt {
		reg.amp[0] += 7
		norm_ok := am.am_check_norm(&reg)
		res.ok = false
		res.refused = !norm_ok
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(reg.amp[0]))
		return res
	}

	norm_ok := am.am_check_norm(&reg)
	if !ok1 || !ok2 || !ok3 || !norm_ok {
		res.ok = false
		res.refused = true
		return res
	}

	am.am_vec_from_packed_i64(input_tag ~ (0xF0F0_1234 if alt else 0x0F0F_4321), &spec)
	am.am_fwht_i64(&spec)
	coh := am.am_spectral_coherence_q8(&spec)

	h := NOV_TRACE_HASH_SEED
	for i in 0 ..< 8 {
		h = nov_mix64(h, u64(u16(reg.amp[i])))
	}
	h = nov_mix64(h, u64(reg.p2_norm))
	h = nov_mix64(h, u64(coh))
	h = nov_mix64(h, u64(spec[0]))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(coh)
	res.val_b = i64(reg.p2_norm)
	return res
}

@(private)
nov_adapter_holo :: proc(input_tag: u64, alt: bool, corrupt: bool, impl_sel: u8) -> (res: Adapter_Call_Result) {
	if impl_sel == 1 {
		// Challenger implementation: holo_resonator RELU_PLUS 3-factor recovery
		res.impl_used = 1
		res.observed_bytes = u32(size_of(holo.Holo_Vec) * 13)
		rng := holo.holo_rng_seed(input_tag ~ 0x484F_4C4F)
		cba: [4]holo.Holo_Vec
		cbb: [4]holo.Holo_Vec
		cbc: [4]holo.Holo_Vec
		for i in 0 ..< 4 {
			cba[i] = holo.holo_rng_vec(&rng)
			cbb[i] = holo.holo_rng_vec(&rng)
			cbc[i] = holo.holo_rng_vec(&rng)
		}
		ta := 2 if alt else 1
		tb := 0 if alt else 2
		tc := 3 if alt else 0
		comp: holo.Holo_Vec
		if corrupt {
			comp = holo.holo_rng_vec(&rng)
		} else {
			comp = holo.holo_vec_xor(
				holo.holo_vec_xor(holo.holo_rot_left_16(cba[ta], 2), holo.holo_rot_left_16(cbb[tb], 1)),
				cbc[tc],
			)
		}

		fres := holo.holo_factorize_3(comp, cba[:], cbb[:], cbc[:], .RELU_PLUS, 16, 4, holo.HOLO_DIM, input_tag + 7)
		if fres.cert != .EXACT && fres.cert != .COMPATIBLE {
			res.ok = false
			res.refused = true
			res.val_a = i64(fres.recon_dot)
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(fres.cert))
			return res
		}
		if corrupt {
			res.ok = false
			res.refused = false
			return res
		}

		h := NOV_TRACE_HASH_SEED
		h = nov_mix64(h, 0x4801)
		h = nov_mix64(h, u64(fres.ia) | (u64(fres.ib) << 8) | (u64(fres.ic) << 16))
		h = nov_mix64(h, u64(fres.recon_dot))
		res.ok = true
		res.refused = false
		res.out_hash = h
		res.val_a = i64(fres.recon_dot)
		res.val_b = i64((fres.ia << 4) | (fres.ib << 2) | fres.ic)
		return res
	}

	// Primary implementation: holo_sdm Hadamard-128 bank router SDM16
	res.impl_used = 0
	res.observed_bytes = u32(size_of(holo.Holo_Vec) * 5 + 64)
	sdm: holo.Holo_SDM16
	holo.holo_sdm16_init(&sdm)
	rng := holo.holo_rng_seed(input_tag ~ (0x9999 if alt else 0x1111))
	cb_vecs: [4]holo.Holo_Vec
	for i in 0 ..< 4 {
		cb_vecs[i] = holo.holo_rng_vec(&rng)
	}
	key := holo.holo_rng_vec(&rng)

	if corrupt {
		// Querying an empty SDM fails energy admission
		adm, _, _, _ := holo.holo_sdm16_query(&sdm, key, cb_vecs[:], 64)
		res.ok = false
		res.refused = !adm
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, 0x4800)
		return res
	}

	b, _, _ := holo.holo_sdm16_route(&sdm, key)
	target_i := 1 if alt else 0
	holo.holo_sdm16_store(&sdm, b, key, cb_vecs[target_i], 4, 0)
	adm, best_i, best_s, bank := holo.holo_sdm16_query(&sdm, key, cb_vecs[:], 1)
	if !adm || best_i != target_i {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(bank))
	h = nov_mix64(h, u64(best_i))
	h = nov_mix64(h, u64(best_s))
	h = nov_mix64(h, key[0])
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = best_s
	res.val_b = i64(best_i)
	return res
}

@(private)
nov_adapter_phantomwing :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	tbl: pw.PW_Cand_Table
	res.observed_bytes = u32(size_of(pw.PW_Shadow_Proposal_64) + size_of(pw.PW_Witness_Receipt_64))

	y_obs := u32(pw.PW_PINS[1] | (pw.PW_PINS[2] & pw.PW_PINS[3])) if alt else u32(pw.PW_PINS[0] ~ pw.PW_PINS[1])
	mask := u32(0x0FFF_FFFF)
	act_res := pw.pw_compile_beam(y_obs, mask, 4, false, 0, &tbl)
	prop, _ := pw.pw_compile_shadow_proposal(&act_res, y_obs ~ 0x0000_00F0, mask, u32(input_tag & 0xFFFF) + 1, &tbl)
	prng := pw.PW_Rng{s = input_tag | 1}

	if corrupt {
		// Force active != challenger on shared-source channel under deception guard -> abstains/refuses
		prop.challenger_tt = prop.active_tt ~ 0x0000_0001
		q_mask := pw.pw_target_disagree_bit(prop.active_tt, prop.challenger_tt, pw.PW_FULL_MASK)
		_, rec := pw.pw_arbitrate_witness(&prop, y_obs, mask, y_obs, q_mask, pw.PW_WIT_SHARED_SOURCE, false, true, &prng)
		if rec.abstained == 1 && rec.independent_ok == 0 && prop.auth_status == pw.PW_AUTH_UNVERIFIED_UNCERTAIN {
			res.ok = false
			res.refused = true
			res.val_a = i64(rec.belnap)
			res.out_hash = rec.digest64
			return res
		}
		res.ok = false
		res.refused = false
		return res
	}

	q_mask := pw.pw_target_disagree_bit(prop.active_tt, prop.challenger_tt, pw.PW_FULL_MASK)
	chosen, rec := pw.pw_arbitrate_witness(&prop, y_obs, mask, y_obs, q_mask, pw.PW_WIT_INDEPENDENT, false, true, &prng)
	if rec.abstained != 0 {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(act_res.tt))
	h = nov_mix64(h, u64(chosen))
	h = nov_mix64(h, rec.digest64)
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(chosen)
	res.val_b = i64(act_res.err)
	return res
}

@(private)
nov_adapter_spectre :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	st := sp.sp_init_basis(3, u16(input_tag & 7), 8)
	res.observed_bytes = u32(size_of(sp.Spectre_State_64))

	ok1 := sp.sp_apply_h(&st, 0)
	ok2 := sp.sp_apply_z(&st, 0) if alt else sp.sp_apply_x(&st, 1)

	if corrupt {
		st.amp[0] += 5
		ok_n := sp.sp_check_norm(&st)
		res.ok = false
		res.refused = !ok_n
		res.val_a = i64(st.belnap)
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, st.custody_digest)
		return res
	}

	ok3 := sp.sp_check_norm(&st)
	bell := sp.sp_prepare_bell(1 if alt else 0)
	b_out, exact0 := sp.sp_readout_bell(&bell)
	if !ok1 || !ok2 || !ok3 || !exact0 {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, st.custody_digest)
	h = nov_mix64(h, u64(st.p2_norm))
	h = nov_mix64(h, u64(u16(st.amp[0])) | (u64(u16(st.amp[1])) << 16))
	h = nov_mix64(h, u64(b_out))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(st.amp[0])
	res.val_b = i64(b_out)
	return res
}

@(private)
nov_adapter_docalc :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	fw: dcl.Dcl_Firewall
	res.observed_bytes = u32(size_of(dcl.Dcl_Firewall) + 16)

	if corrupt {
		// Narcissus dream-root refusal + contradictory CUT guard refusal
		_, d_props, adm := dcl.dream_firewall_admit(&fw, .Dream_Witness, input_tag | 1, false)
		cut_ok, _ := dcl.cut_join_world_guard({mask = 0xF, val = 0x1}, {mask = 0xF, val = 0x2})
		if !adm && d_props == 1 && !cut_ok {
			res.ok = false
			res.refused = true
			res.val_a = i64(d_props)
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, d_props | 0xDC00)
			return res
		}
		res.ok = false
		res.refused = false
		return res
	}

	base_lut := u64(0xFF00_F0F0_CCCC_AAAA) if alt else u64(0xFFFF_0000_AAAA_5555)
	lut := base_lut ~ ((input_tag & 0xFF) * 0x0101_0101_0101_0101)
	b0 := dcl.pins6_banzhaf_inf(lut, 0)
	v01 := dcl.pins6_volterra_2nd(lut, 0, 1)
	anf := dcl.pins6_to_anf(lut)
	n_act, _, adm := dcl.dream_firewall_admit(&fw, .Actual_Witness, input_tag | 1, false)
	if !adm || n_act != 1 {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(b0) | (u64(v01) << 32))
	h = nov_mix64(h, anf)
	h = nov_mix64(h, u64(n_act))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(b0)
	res.val_b = i64(v01)
	return res
}

@(private)
nov_adapter_forage :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	c: frg.Frg_Cusum_64
	frg.frg_cusum_init(&c, 256, 8, 0)
	sigs := [4]u64{0x0F0F_0F0F, 0x3333_3333, 0x5555_5555, 0x00FF_00FF}
	res.observed_bytes = u32(size_of(frg.Frg_Cusum_64) + size_of(sigs))

	if corrupt {
		alarm: u8 = 0
		for _ in 0 ..< 8 {
			al := frg.frg_cusum_step_dual(&c, 32)
			if al != 0 {
				alarm = al
			}
		}
		if alarm == frg.FRG_BELNAP_CONTESTED || c.fast_alarms > 0 {
			res.ok = false
			res.refused = true
			res.val_a = i64(alarm)
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, u64(alarm) | 0xF000)
			return res
		}
		res.ok = false
		res.refused = false
		return res
	}

	al0 := frg.frg_cusum_step_dual(&c, 1 if alt else 0)
	miss := [4]i32{0, 2 if alt else 1, 3, 1 if alt else 4}
	visits: [8]i32
	quar: [8]u8
	pick := frg.frg_soft_minimax_pick(sigs[:], miss[:], visits[:], quar[:], 4, 8, 1024, 2, false, true, true)
	w := frg.frg_pow2_neg_q16(i64(((input_tag & 7) + (4 if alt else 1)) << 10))
	if al0 != 0 || pick < 0 {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(c.mu_q8))
	h = nov_mix64(h, u64(pick))
	h = nov_mix64(h, u64(w))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(w)
	res.val_b = i64(pick)
	return res
}

@(private)
nov_adapter_crossbar :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	x: [64]i32
	p: [64]i32
	signs: [64]i8
	s := input_tag ~ (0x2468 if alt else 0x1357)
	for i in 0 ..< 64 {
		v := i32((nov_sm64(&s) & 15) + 1)
		x[i] = v
		p[i] = v + (2 if alt else 1)
		signs[i] = 1 if (i & 1) == 0 else -1
	}
	res.observed_bytes = u32(size_of(x) + size_of(p) + size_of(signs))

	if corrupt {
		zero_p: [64]i32
		d := cb.cb_dot_i32(x[:], zero_p[:])
		xn := cb.cb_norm2_i32(x[:])
		pn := cb.cb_norm2_i32(zero_p[:])
		adm := cb.cb_angular_admit(d, xn, pn, 1, 2)
		res.ok = false
		res.refused = !adm
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, 0xCB00)
		return res
	}

	sig := cb.cb_sfwht_sign_u64(x[:], signs[:])
	d := cb.cb_dot_i32(x[:], p[:])
	xn := cb.cb_norm2_i32(x[:])
	pn := cb.cb_norm2_i32(p[:])
	adm := cb.cb_angular_admit(d, xn, pn, 1, 2)
	if !adm {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, sig)
	h = nov_mix64(h, u64(d))
	h = nov_mix64(h, u64(xn))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(d)
	res.val_b = i64(sig & 0x7FFF_FFFF)
	return res
}

@(private)
nov_adapter_homeostasis :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	x: [16]i32
	out: [16]i32
	for i in 0 ..< 16 {
		x[i] = i32(((int(input_tag) + i * 7) & 63) + (40 if alt else 12))
	}
	res.observed_bytes = u32(size_of(x) + size_of(out))

	if corrupt {
		_, ok_r := hm.hm_rsqrt_exact_q(0, 16)
		res.ok = false
		res.refused = !ok_r
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, 0x4D00)
		return res
	}

	hm.hm_rmsnorm_deferred(x[:], out[:], 16)
	rsq, ok_r := hm.hm_rsqrt_exact_q(u128(100 + (input_tag & 63) + (40 if alt else 0)), 16)
	if !ok_r || rsq == 0 {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(rsq))
	h = nov_mix64(h, u64(out[0]) | (u64(out[1]) << 32))
	h = nov_mix64(h, u64(out[15]))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(rsq)
	res.val_b = i64(out[0])
	return res
}

@(private)
nov_adapter_hepar :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	w: hpr.Hpr_World
	w.pairs = {{3, 4}, {5, 6}, {7, 8}}
	w.base = 0b0000_0001_0000_1000 if alt else 0b0000_0000_0100_1000
	w.root = 1 if alt else 0
	for t in 0 ..< 80 {
		w.tr[t] = hpr.Hpr_Req{
			id   = u8((t + int(input_tag & 7) + (2 if alt else 0)) % 9),
			cap  = 3,
			harm = 0,
		}
	}
	res.observed_bytes = u32(size_of(hpr.Hpr_World) + size_of(hpr.Hpr_Run_Out))

	if corrupt {
		// Contradictory witness bytes -> hepar_regen_from_exp abstains (n_matches == 0)
		xs := [2]u8{0x5A, 0x5A}
		ys := [2]u8{0, 1}
		_, _, _, _, n_matches := hpr.hepar_regen_from_exp(xs[:], ys[:])
		if n_matches == 0 {
			res.ok = false
			res.refused = true
			res.val_a = 0
			res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, 0x4E00)
			return res
		}
		res.ok = false
		res.refused = false
		return res
	}

	losses, best_r := hpr.hepar_echo_assay(&w)
	tier := hpr.hepar_select_insurance_tier(u32(10 + (input_tag & 15) + (30 if alt else 0)), 100)
	run_out := hpr.hepar_run_policy(&w, .Shelf if alt else .Guard)
	if run_out.cost <= 0 {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, u64(losses[0]) | (u64(losses[1]) << 16) | (u64(losses[2]) << 32))
	h = nov_mix64(h, u64(best_r) | (u64(tier) << 8))
	h = nov_mix64(h, u64(run_out.cost) | (u64(run_out.hits) << 32))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(run_out.cost)
	res.val_b = i64(tier)
	return res
}

@(private)
nov_adapter_prism :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	n := 6
	exp_hist: [13]u32
	for w in 1 ..= n {
		exp_hist[w] = u32(pr.pr_comb(n, w))
	}
	res.observed_bytes = u32(size_of(pr.PRISM_GF2_Mat) + size_of(pr.PRISM_P3_Dim_Result))

	if corrupt {
		// Singular matrix (all zero rows) fails conservation check
		bad_g := pr.PRISM_GF2_Mat{n = n}
		ok_c, _ := pr.pr_check_conservation_gf(bad_g, &exp_hist)
		res.ok = false
		res.refused = !ok_c
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, 0x5000)
		return res
	}

	a_star := u16(0x2B) if alt else u16((1 << uint(n)) - 1)
	if (input_tag & 1) != 0 && !alt {
		a_star = 0x3D
	}
	g := pr.pr_gf2_make_row_inv(a_star, n)
	ok_cons, dig := pr.pr_check_conservation_gf(g, &exp_hist)
	p3 := pr.pr_p3_solve_dim(8 if alt else 6)
	if !ok_cons || !p3.d_invar_ok || !p3.decouple_ok {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, dig)
	h = nov_mix64(h, u64(p3.a_rand.num))
	h = nov_mix64(h, u64(p3.a_rand.den))
	h = nov_mix64(h, u64(p3.dim_n))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = i64(p3.d_opt.num)
	res.val_b = i64(p3.dim_n)
	return res
}

@(private)
nov_adapter_bolmo_zf :: proc(input_tag: u64, alt: bool, corrupt: bool) -> (res: Adapter_Call_Result) {
	wb := [4]i32{10, 20, 30, 40}
	wpt := [4]i32{2, 4, 6, 8}
	wit := [4]i32{5, 9, 13, 17}
	wout: [4]i32
	masks := blm.blm_build_utf8_masks()
	logits: [512]i64
	res.observed_bytes = u32(size_of(logits) + size_of(masks))

	if corrupt {
		// Negative embedding alignment cosine fails guarded task arithmetic merge
		admitted := blm.blm_task_arithmetic_merge_guarded(wb[:], wpt[:], wit[:], -50, 10000, 128, wout[:])
		res.ok = false
		res.refused = !admitted
		res.out_hash = nov_mix64(NOV_TRACE_HASH_SEED, 0xB100)
		return res
	}

	p2 := blm.blm_pow2_neg_q16(i64(((input_tag & 15) + (7 if alt else 2)) << 10))
	lg := blm.blm_log2_pos_q12(1024 + (input_tag & 255) + (512 if alt else 0))
	st := blm.blm_utf8_next_state(0, u8('B') if alt else u8('A'))

	for i in 0 ..< 512 {
		logits[i] = i64(-4096)
	}
	peak_a := int('A') + int(input_tag & 15)
	peak_b := int('a') + int(input_tag & 15)
	logits[peak_a] = 8192 if !alt else 4096
	logits[peak_b] = 4096 if !alt else 8192

	b_star, c_star, next_rng := blm.blm_sample_fused_512_bucket256(&logits, &masks[st], 60000, 1024, 256, input_tag | 1)
	merged := blm.blm_task_arithmetic_merge_guarded(wb[:], wpt[:], wit[:], 90, 10000, 128, wout[:])
	if !merged || st != 0 {
		res.ok = false
		res.refused = true
		return res
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, p2)
	h = nov_mix64(h, u64(lg))
	h = nov_mix64(h, u64(b_star) | (u64(c_star) << 8))
	h = nov_mix64(h, next_rng)
	h = nov_mix64(h, u64(wout[0]))
	res.ok = true
	res.refused = false
	res.out_hash = h
	res.val_a = lg
	res.val_b = i64(b_star)
	return res
}

// ============================================================================
// Required Exported Dispatchers & Verifiers
// ============================================================================

nov_call_fixed_adapter :: proc(id: Fixed_Id, input_tag: u64, alt: bool, corrupt: bool) -> Adapter_Call_Result {
	switch id {
	case .Dendrite_Axon: return nov_adapter_dendrite_axon(input_tag, alt, corrupt)
	case .Vitalis:       return nov_adapter_vitalis(input_tag, alt, corrupt)
	case .Mnemosyne:     return nov_adapter_mnemosyne(input_tag, alt, corrupt)
	case .CbWA:          return nov_adapter_cbwa(input_tag, alt, corrupt)
	}
	return Adapter_Call_Result{ok = false, refused = true}
}

nov_call_socket_adapter :: proc(id: Sock_Id, input_tag: u64, alt: bool, corrupt: bool, impl_sel: u8 = 0) -> Adapter_Call_Result {
	switch id {
	case .Ocelli:        return Adapter_Call_Result{ok = false, refused = true}
	case .Phase_Warper:  return nov_adapter_phase_warper(input_tag, alt, corrupt)
	case .Boundary:      return nov_adapter_boundary(input_tag, alt, corrupt, impl_sel)
	case .Synapse:       return nov_adapter_synapse(input_tag, alt, corrupt, impl_sel)
	case .ACT:           return nov_adapter_act(input_tag, alt, corrupt)
	case .Attention:     return nov_adapter_attention(input_tag, alt, corrupt, impl_sel)
	case .Chronocyte:    return nov_adapter_chronocyte(input_tag, alt, corrupt)
	case .Glasswing:     return nov_adapter_glasswing(input_tag, alt, corrupt, impl_sel)
	case .Chronospindle: return nov_adapter_chronospindle(input_tag, alt, corrupt)
	case .Reality_Sigma: return nov_adapter_reality_sigma(input_tag, alt, corrupt)
	case .CREDIT:        return nov_adapter_credit(input_tag, alt, corrupt)
	case .Aether:        return nov_adapter_aether(input_tag, alt, corrupt)
	case .HOLO:          return nov_adapter_holo(input_tag, alt, corrupt, impl_sel)
	case .Phantomwing:   return nov_adapter_phantomwing(input_tag, alt, corrupt)
	case .SPECTRE:       return nov_adapter_spectre(input_tag, alt, corrupt)
	case .DO_CALC:       return nov_adapter_docalc(input_tag, alt, corrupt)
	case .FORAGE:        return nov_adapter_forage(input_tag, alt, corrupt)
	case .Crossbar:      return nov_adapter_crossbar(input_tag, alt, corrupt)
	case .Homeostasis:   return nov_adapter_homeostasis(input_tag, alt, corrupt)
	case .HEPAR:         return nov_adapter_hepar(input_tag, alt, corrupt)
	case .PRISM:         return nov_adapter_prism(input_tag, alt, corrupt)
	case .BOLMO_ZF:      return nov_adapter_bolmo_zf(input_tag, alt, corrupt)
	}
	return Adapter_Call_Result{ok = false, refused = true}
}

nov_verify_all_25_non_eye_bindings :: proc() -> (checks: [25]Nov_Binding_Check) {
	fixed_names := [4]string{"Dendrite-Axon", "Vitalis", "Mnemosyne", "CbWA"}
	for fi in 0 ..< 4 {
		fid := Fixed_Id(fi)
		tag := u64(0x2026_1223) + u64(fi) * 131
		res_a := nov_call_fixed_adapter(fid, tag, false, false)
		res_b := nov_call_fixed_adapter(fid, tag, true, false)
		res_a2 := nov_call_fixed_adapter(fid, tag, false, false)
		res_bad := nov_call_fixed_adapter(fid, tag, false, true)

		nt_ok := res_a.ok && !res_a.refused && res_a.observed_bytes > 0
		pc_ok := res_b.ok && !res_b.refused && res_a.out_hash != res_b.out_hash
		rep_ok := res_a2.ok && res_a2.out_hash == res_a.out_hash && res_a2.val_a == res_a.val_a && res_a2.val_b == res_a.val_b
		cor_ok := res_bad.refused && !res_bad.ok

		checks[fi] = Nov_Binding_Check{
			name              = fixed_names[fi],
			category          = "fixed",
			slot_or_id        = u8(fi),
			bound_kind        = .Integer_Exact,
			nontrivial_ok     = nt_ok,
			paired_changed_ok = pc_ok,
			reproducible_ok   = rep_ok,
			corruption_ref_ok = cor_ok,
			observed_bytes    = res_a.observed_bytes,
			out_a_hash        = res_a.out_hash,
			out_b_hash        = res_b.out_hash,
			all_ok            = nt_ok && pc_ok && rep_ok && cor_ok,
		}
	}

	cat := nov_default_catalog()
	for si in 1 ..< NOV_NUM_SOCKETS {
		sid := Sock_Id(si)
		tag := u64(0x50C4_E700) + u64(si) * 257
		res_a := nov_call_socket_adapter(sid, tag, false, false, 0)
		res_b := nov_call_socket_adapter(sid, tag, true, false, 0)
		res_a2 := nov_call_socket_adapter(sid, tag, false, false, 0)
		res_bad := nov_call_socket_adapter(sid, tag, false, true, 0)

		nt_ok := res_a.ok && !res_a.refused && res_a.observed_bytes > 0
		pc_ok := res_b.ok && !res_b.refused && res_a.out_hash != res_b.out_hash
		rep_ok := res_a2.ok && res_a2.out_hash == res_a.out_hash && res_a2.val_a == res_a.val_a && res_a2.val_b == res_a.val_b
		cor_ok := res_bad.refused && !res_bad.ok

		checks[3 + si] = Nov_Binding_Check{
			name              = cat[si].name,
			category          = "socket",
			slot_or_id        = u8(si),
			bound_kind        = .Integer_Exact,
			nontrivial_ok     = nt_ok,
			paired_changed_ok = pc_ok,
			reproducible_ok   = rep_ok,
			corruption_ref_ok = cor_ok,
			observed_bytes    = res_a.observed_bytes,
			out_a_hash        = res_a.out_hash,
			out_b_hash        = res_b.out_hash,
			all_ok            = nt_ok && pc_ok && rep_ok && cor_ok,
		}
	}
	return checks
}

nov_verify_challenger_switches :: proc() -> (tested: u32, passed: u32) {
	challengers := [5]Sock_Id{.Boundary, .Synapse, .Attention, .Glasswing, .HOLO}
	for i in 0 ..< len(challengers) {
		sid := challengers[i]
		tested += 1
		tag := u64(0xC4A1_1E00) + u64(i) * 97
		r0 := nov_call_socket_adapter(sid, tag, false, false, 0)
		r1_a := nov_call_socket_adapter(sid, tag, false, false, 1)
		r1_b := nov_call_socket_adapter(sid, tag, true, false, 1)
		r1_a2 := nov_call_socket_adapter(sid, tag, false, false, 1)
		r1_bad := nov_call_socket_adapter(sid, tag, false, true, 1)

		ok := r0.ok && !r0.refused && r0.impl_used == 0 &&
			r1_a.ok && !r1_a.refused && r1_a.impl_used == 1 &&
			r1_b.ok && !r1_b.refused && r1_a.out_hash != r1_b.out_hash &&
			r1_a2.ok && r1_a2.out_hash == r1_a.out_hash &&
			r0.out_hash != r1_a.out_hash &&
			r1_bad.refused && !r1_bad.ok
		if ok {
			passed += 1
		}
	}
	return tested, passed
}
