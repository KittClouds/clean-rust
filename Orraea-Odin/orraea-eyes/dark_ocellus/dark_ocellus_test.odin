package dark_ocellus

import "core:mem"
import "core:testing"
import abi "../ocellus_abi"

@(test)
test_dark_ocellus_abi_projection_and_fail_closed :: proc(t: ^testing.T) {
	ev := Dark_Evidence_64{
		witness_num    = 7,
		witness_den    = 2,
		void_mask      = 0xF000_0000_0000_0001,
		consult_mask   = 0x8000_0000_0000_0005, // high bits retained in Dark_Evidence_64!
		origin_root    = 0xD4B0_0001,
		ebch_syndrome  = 0x1234,
		h1_modulus     = 2,
		h1_residual    = 1,
		decoded_slot_a = 3,
		decoded_slot_b = 61,
		probe_cost     = 14,
		reopen_bytes   = 0,
		kind           = .Dark_Linear_Decoded,
		cause_mask     = 0x01,
		belnap         = u8(abi.Belnap_Val.True),
		flags          = DARK_FLAG_TACTILE_ANCHOR,
		gen_epoch      = 9,
	}
	rec, ok := project_dark_to_ocellus(ev, 5, 10)
	testing.expect(t, ok, "valid Dark_Evidence_64 projects cleanly")
	testing.expect_value(t, rec.ocellus, abi.Ocellus_Kind.Blind_Scout)
	testing.expect_value(t, rec.bound_lo, f64(3))
	testing.expect_value(t, rec.bound_hi, f64(4))
	testing.expect_value(t, rec.identity, abi.Identity_Status.Confirmed_Distinct)
	testing.expect(t, rec.consult_mask != 0, "high bits folded into projection digest")

	// Reject den == 0, |num| > 2^53, causal violation (source > avail), and Dark_Refused_Fail_Closed
	bad_den := ev; bad_den.witness_den = 0
	_, ok_den := project_dark_to_ocellus(bad_den, 5, 10)
	testing.expect(t, !ok_den, "witness_den==0 refused")

	bad_mag := ev; bad_mag.witness_num = (i64(1) << 53) + 1
	_, ok_mag := project_dark_to_ocellus(bad_mag, 5, 10)
	testing.expect(t, !ok_mag, "|witness_num|>2^53 refused")

	_, ok_cau := project_dark_to_ocellus(ev, 12, 10)
	testing.expect(t, !ok_cau, "causal violation refused")

	// Negative fraction outward rounding: -7/2 -> [-4, -3]
	neg_ev := ev; neg_ev.witness_num = -7; neg_ev.witness_den = 2
	nrec, nok := project_dark_to_ocellus(neg_ev, 5, 10)
	testing.expect(t, nok && nrec.bound_lo == f64(-4) && nrec.bound_hi == f64(-3), "negative outward rounding")

	// Correlated noise quarantine flag propagated to SLIP_QUARANTINED
	cn := ev; cn.flags |= DARK_FLAG_CORR_NOISE_SUSPECT
	crec, cok := project_dark_to_ocellus(cn, 5, 10)
	testing.expect(t, cok && (crec.flags & abi.OCELLUS_FLAG_SLIP_QUARANTINED) != 0, "corr_noise flag propagated")

	// Secret-blind O_veto bit1 propagated to IS_PROVISIONAL
	vt := ev; vt.flags |= DARK_FLAG_BELAY_VETO_ONLY
	vrec, vok := project_dark_to_ocellus(vt, 5, 10)
	testing.expect(t, vok && (vrec.flags & abi.OCELLUS_FLAG_IS_PROVISIONAL) != 0, "O_veto flag propagated")

	// Zero warm allocations across 256 cycles
	ta: mem.Tracking_Allocator
	mem.tracking_allocator_init(&ta, context.allocator)
	defer mem.tracking_allocator_destroy(&ta)
	old := context.allocator
	context.allocator = mem.tracking_allocator(&ta)
	defer context.allocator = old
	before := ta.total_allocation_count
	for _ in 0..<256 {
		_, _ = project_dark_to_ocellus(ev, 5, 10)
	}
	testing.expect_value(t, ta.total_allocation_count - before, i64(0))
}
