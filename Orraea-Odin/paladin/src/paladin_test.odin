package paladin

import "core:testing"
import "core:math/bits"

@(test)
test_pa_g1_bch64_and_weight4_wall :: proc(t: ^testing.T) {
	tbl: Bch64_Tables
	bch64_tables_init(&tbl)

	// 1. Self-orthogonal (H*H^T == 0) & doubly-even (all 8,192 span elements wt % 4 == 0)
	for i in 0..<BCH64_M {
		for j in 0..<BCH64_M {
			testing.expect(t, (bits.count_ones(BCH64_MASKS[i] & BCH64_MASKS[j]) & 1) == 0)
		}
	}
	for mask in 0..<BCH64_SYN_SPACE {
		v: u64 = 0
		for b in 0..<BCH64_M {
			if ((mask >> u32(b)) & 1) != 0 {
				v ~= BCH64_MASKS[b]
			}
		}
		testing.expect(t, (bits.count_ones(v) & 3) == 0)
	}

	// 2. Weight-6 exact logical codeword (0,1,3,22,57,63)
	w6: u64 = (u64(1)<<0) | (u64(1)<<1) | (u64(1)<<3) | (u64(1)<<22) | (u64(1)<<57) | (u64(1)<<63)
	testing.expect(t, bch64_syndrome(w6) == 0 && !bch64_in_gauge(&tbl, w6))

	// 3. Exhaustive weight-3 rejection (41,664 rejected, 0 miscorrected!)
	w3_mis: u32 = 0
	for a in 0..<64 {
		sa := tbl.cols64[a]
		for b := a + 1; b < 64; b += 1 {
			sab := sa ~ tbl.cols64[b]
			for c := b + 1; c < 64; c += 1 {
				syn := sab ~ tbl.cols64[c]
				if tbl.single_lut[syn] != 0xFF || tbl.pair_lut[syn] != 0xFFFF || syn == 0 {
					w3_mis += 1
				}
			}
		}
	}
	testing.expect(t, w3_mis == 0)

	// 4. Non-automorphism weight-2 lift T = (I + P_cyc) + Gauge (0/1,280 logical fails!)
	cur := w6
	fails: u32 = 0
	for _ in 0..<20 {
		tgt := cur ~ bch64_apply_perm(&tbl.perm_cyc, cur)
		for q in 0..<64 {
			oc := bch64_apply_lift_i_plus_cyc_gauge(&tbl, cur ~ (u64(1) << u32(q)))
			rep, rcpt := bch64_repair_blind(&tbl, oc)
			if rcpt.status == .REJECTED_OUT_OF_RADIUS || !bch64_in_gauge(&tbl, rep ~ tgt) {
				fails += 1
			}
		}
		cur = bch64_apply_perm(&tbl.perm_cyc, cur)
	}
	testing.expect(t, fails == 0)

	// 5. Negative control weight-3 lift (alpha_G = 3 > t_out = 2 -> rejected!)
	w3_rej: u32 = 0
	for q in 0..<64 {
		oc := bch64_apply_lift_w3_neg(&tbl, w6 ~ (u64(1) << u32(q)))
		_, rcpt := bch64_repair_blind(&tbl, oc)
		if rcpt.status == .REJECTED_OUT_OF_RADIUS {
			w3_rej += 1
		}
	}
	testing.expect(t, w3_rej >= 60)
}

@(test)
test_pa_g2_bb72_joint_wt2_guard :: proc(t: ^testing.T) {
	tbl: Bb72_Tables
	bb72_tables_init(&tbl)

	// 1. Exhaustive (1 data + 1 syndrome) = 2,592 pairs -> 2,592/2,592 exact (2,376 immediate + 216 3-check)
	imm: u32 = 0
	chk3: u32 = 0
	for q in 0..<BB72_N {
		qv: Bb72_Vec
		bb72_vec_set(&qv, q)
		for cb in 0..<BB72_HALF {
			err_hat, rcpt := bb72_decode_2layer_guarded(&tbl, tbl.col_syns[q] ~ (u64(1) << u32(cb)), true)
			testing.expect(t, err_hat.lo == qv.lo && err_hat.hi == qv.hi)
			if rcpt.status == .REPAIRED_WITHIN_RADIUS {
				imm += 1
			} else if rcpt.status == .AMBIGUOUS_3CHECK_REQUIRED {
				testing.expect(t, bits.count_ones(rcpt.recheck_mask_u64) == 3)
				chk3 += 1
			}
		}
	}
	testing.expect(t, imm == 2376 && chk3 == 216)

	// 2. Exhaustive (0 data + 2 syndrome) = 630 pairs: unguarded=216 silent vs guarded=0 silent!
	ung_sil: u32 = 0
	grd_sil: u32 = 0
	grd_flg: u32 = 0
	for a in 0..<BB72_HALF {
		for b := a + 1; b < BB72_HALF; b += 1 {
			eta := (u64(1) << u32(a)) | (u64(1) << u32(b))
			_, ru := bb72_decode_2layer_guarded(&tbl, eta, false)
			if ru.status == .REPAIRED_WITHIN_RADIUS || ru.status == .CERTIFIED_CLEAN {
				ung_sil += 1
			}
			_, rg := bb72_decode_2layer_guarded(&tbl, eta, true)
			if rg.status == .REPAIRED_WITHIN_RADIUS || rg.status == .CERTIFIED_CLEAN {
				grd_sil += 1
			} else if rg.status == .AMBIGUOUS_3CHECK_REQUIRED {
				grd_flg += 1
			}
		}
	}
	testing.expect(t, ung_sil == 216 && grd_sil == 0 && grd_flg == 216)
}

@(test)
test_pa_g3_e8_lattice_kissing_and_spikes :: proc(t: ^testing.T) {
	// 1. All 240 E_8(16) minimal vectors self-decode identically
	kiss_ok: u32 = 0
	for i in 0..<8 {
		for j := i + 1; j < 8; j += 1 {
			for si in ([2]i32{-16, 16}) {
				for sj in ([2]i32{-16, 16}) {
					v: [8]i32
					v[i] = si; v[j] = sj
					got, disp := decode_e8_scaled(v, 3)
					if got == v && disp == 0 { kiss_ok += 1 }
				}
			}
		}
	}
	for mask in 0..<256 {
		if (bits.count_ones(u32(mask)) & 1) == 0 {
			v: [8]i32
			for i in 0..<8 {
				v[i] = ((mask >> u32(i)) & 1) != 0 ? -8 : 8
			}
			got, disp := decode_e8_scaled(v, 3)
			if got == v && disp == 0 { kiss_ok += 1 }
		}
	}
	testing.expect(t, kiss_ok == 240)

	// 2. Spike (+9 on coord 0, 0 elsewhere): Z^8 slips to 16 while E_8 snaps back to 0!
	spike := [8]i32{9, 0, 0, 0, 0, 0, 0, 0}
	z_out, _ := lattice_stabilize_8d(spike, .Z8_LINF, 3)
	e_out, _ := lattice_stabilize_8d(spike, .E8_L2, 3)
	testing.expect(t, z_out[0] == 16 && e_out[0] == 0)

	// 3. L_inf box corner (+6 on all 8 coords): Z^8 snaps back to 0 while E_8 slips to (+8)^8!
	box := [8]i32{6, 6, 6, 6, 6, 6, 6, 6}
	zb, _ := lattice_stabilize_8d(box, .Z8_LINF, 3)
	eb, _ := lattice_stabilize_8d(box, .E8_L2, 3)
	testing.expect(t, zb[0] == 0 && eb[0] == 8)
}

@(test)
test_pa_g4_stream_and_floquet :: proc(t: ^testing.T) {
	u0: u64 = 0x1122334455667788
	u1: u64 = 0xAABBCCDDEEFF0011
	u2: u64 = 0x0123456789ABCDEF
	u3: u64 = 0xFEDCBA9876543210
	p1 := stream_parity_p(u1, u0)
	p2 := stream_parity_p(u2, u1)
	q3 := stream_parity_q(u3, u1)
	burst: u64 = 0xDEADBEEFCAFEBABE

	rep_d, rd := stream_window_repair_u64(u0, u1 ~ burst, u2, u3, p1, p2, q3)
	testing.expect(t, rep_d == u1 && rd.status == .REPAIRED_WITHIN_RADIUS)

	rep_p, rp := stream_window_repair_u64(u0, u1, u2, u3, p1 ~ burst, p2, q3)
	testing.expect(t, rep_p == u1 && rp.status == .CERTIFIED_CLEAN)

	// Period-3 Floquet honeycomb: all 18 single-qubit Pauli faults fire 2-of-3 plaquettes
	px := Pauli_6{63, 0}; py := Pauli_6{63, 63}; pz := Pauli_6{0, 63}
	det: u32 = 0
	for q in 0..<6 {
		bit := u8(1) << u32(q)
		for pe in ([3]Pauli_6{{bit, 0}, {0, bit}, {bit, bit}}) {
			if symplectic_inner_6(pe, px) + symplectic_inner_6(pe, py) + symplectic_inner_6(pe, pz) == 2 {
				det += 1
			}
		}
	}
	testing.expect(t, det == 18)
}

@(test)
test_pa_g5_morphogenetic_interlocks :: proc(t: ^testing.T) {
	rm: Rm16_Tables
	rm16_tables_init(&rm)

	// 1. Exact promoted_mask == 0b1000000 (isolates ONLY promoted bit #6!)
	pmask := morph_compute_hazard_mask(&rm)
	testing.expect(t, pmask == (u64(1) << 6))

	// 2. Unscrubbed nonzero-syndrome migration refuses fail-closed!
	_, r_ref := morph_migrate_rm16_g1_to_g2(&rm, RM16_L1[0] ~ u16(1), false)
	testing.expect(t, r_ref.status == .REFUSED_UNSCRUBBED_MIGRATION)

	// 3. Scrubbed migration on zero-syndrome state with gauge drift flags UNRESOLVED_GAUGE_PROMOTED!
	c := RM16_L1[0] ~ RM16_L1[3] ~ RM16_G1[1] // gauge drift along x0!
	mig, r_ok := morph_migrate_rm16_g1_to_g2(&rm, c ~ u16(8), true)
	testing.expect(t, r_ok.status == .UNRESOLVED_GAUGE_PROMOTED && r_ok.promoted_logical_mask == (u64(1) << 6))
	// Original 6 logical bits intact despite gauge drift & 1-bit physical error!
	testing.expect(t, (bits.count_ones(mig & rm.o_duals[0]) & 1) == 1)
	testing.expect(t, (bits.count_ones(mig & rm.o_duals[3]) & 1) == 1)
	testing.expect(t, (bits.count_ones(mig & rm.o_duals[1]) & 1) == 0)
}
