package paladin

import "core:testing"

// Each of these failed on the package as delivered.

@(test)
test_stream_never_calls_a_wrong_word_clean :: proc(t: ^testing.T) {
	u0, u1, u2, u3: u64 = 0x1122334455667788, 0xAABBCCDDEEFF0011, 0x0123456789ABCDEF, 0xFEDCBA9876543210
	p1, p2, q3 := stream_parity_p(u1, u0), stream_parity_p(u2, u1), stream_parity_q(u3, u1)
	out, r := stream_window_repair_u64(u0, u1 ~ 0xFF, u2 ~ 0xF000, u3 ~ 0x7, p1, p2, q3)
	testing.expect(t, r.status == .REJECTED_OUT_OF_RADIUS && out == u1 ~ 0xFF)

	// The same bits hit in two neighbours look like damage here. Refused, not "repaired" into a wrong word.
	out, r = stream_window_repair_u64(u0, u1, u2 ~ rot64_l(4, 13), u3 ~ rot64_l(4, 29), p1, p2, q3)
	testing.expect(t, r.status == .REJECTED_OUT_OF_RADIUS && out == u1)

	out, r = stream_window_repair_u64(u0, u1, u2, u3 ~ 1, p1, p2, q3)
	testing.expect(t, r.status == .CERTIFIED_CLEAN && r.flags == PALADIN_FLAG_SIDE_FAULT && out == u1)
}

@(test)
test_lattice_rejects_what_it_cannot_be_sure_of :: proc(t: ^testing.T) {
	half := [8]i32{8, 0, 0, 0, 0, 0, 0, 0} // halfway between two points of Z^8
	out, r := lattice_stabilize_8d(half, .Z8_LINF, 3)
	testing.expect(t, r.status == .REJECTED_OUT_OF_RADIUS && out == half)
	hole := [8]i32{16, 0, 0, 0, 0, 0, 0, 0} // a deepest hole of E_8
	out, r = lattice_stabilize_8d(hole, .E8_L2, 3)
	testing.expect(t, r.status == .REJECTED_OUT_OF_RADIUS && out == hole && r.error_witness_u64 == 256)
	out, r = lattice_stabilize_8d(hole, .D4_PAIR, 3)
	testing.expect(t, r.status == .REJECTED_OUT_OF_RADIUS && out == hole)
	near := [8]i32{11, 0, 0, 0, 0, 0, 0, 0} // 121 < 128
	out, r = lattice_stabilize_8d(near, .E8_L2, 3)
	testing.expect(t, r.status == .REPAIRED_WITHIN_RADIUS && out == [8]i32{})
	huge := [8]i32{max(i32), 0, 0, 0, 0, 0, 0, 0}
	out, r = lattice_stabilize_8d(huge, .E8_L2, 3)
	testing.expect(t, r.status == .REJECTED_OUT_OF_RADIUS && out == huge)
	_, r = lattice_stabilize_8d(near, .E8_L2, 40)
	testing.expect(t, r.status == .REJECTED_OUT_OF_RADIUS)
}

@(test)
test_morph_reports_repairs_and_needs_real_evidence :: proc(t: ^testing.T) {
	bch: Bch64_Tables
	rm: Rm16_Tables
	p: [16]u64
	bch64_tables_init(&bch)
	rm16_tables_init(&rm)
	morph_p_cols_init(&bch, &p)
	good, r := morph_migrate_16_to_64(&rm, &p, RM16_L1[0], true)
	testing.expect(t, r.status == .CERTIFIED_CLEAN && r.repaired_weight == 0)
	fixed, r2 := morph_migrate_16_to_64(&rm, &p, RM16_L1[0] ~ 1, true)
	testing.expect(t, r2.status == .REPAIRED_WITHIN_RADIUS && fixed == good)
	for g in RM16_G1 { testing.expect(t, bch64_in_gauge(&bch, morph_apply_p(&p, g))) }
	for l in RM16_L1 {
		w := morph_apply_p(&p, l)
		testing.expect(t, bch64_syndrome(w) == 0 && !bch64_in_gauge(&bch, w))
	}

	state, wait := morph_migrate_rm16_g1_to_g2(&rm, RM16_L1[2] ~ RM16_G1[1], true)
	same, no := morph_discharge_witness(&rm, state, wait, 0x3F, 0) // bit 6 was not witnessed
	testing.expect(t, no.status == .UNRESOLVED_GAUGE_PROMOTED && same == state)
	same, no = morph_discharge_ledger(&rm, state, wait, RM16_L1[1]) // a logical value, not drift
	testing.expect(t, no.status == .UNRESOLVED_GAUGE_PROMOTED && same == state)
	settled, yes := morph_discharge_witness(&rm, state, wait, 0x40, 0)
	testing.expect(t, yes.status == .CERTIFIED_CLEAN && settled == RM16_L1[2] && yes.flags == PALADIN_FLAG_SCRUBBED | PALADIN_FLAG_DISCHARGED)
	settled, yes = morph_discharge_ledger(&rm, state, wait, RM16_G1[1])
	testing.expect(t, yes.status == .CERTIFIED_CLEAN && settled == RM16_L1[2])
}

@(test)
test_receipt_chain_sees_every_bit :: proc(t: ^testing.T) {
	r := receipt_init(.BB72, .REPAIRED_WITHIN_RADIUS, 2)
	receipt_seal(&r, 7, 0x1234)
	testing.expect(t, receipt_verify(r, 7, 0x1234) && !receipt_verify(r, 7, 0x1235) && !receipt_verify(r, 8, 0x1234))
	for bit in 0..<512 {
		raw := transmute([64]u8)r
		raw[bit >> 3] ~= u8(1) << u32(bit & 7)
		testing.expect(t, !receipt_verify(transmute(Paladin_Receipt_64)raw, 7, 0x1234))
	}
}
