package syzygy

import "core:mem"
import "core:os"
import "core:testing"

@(test)
test_syz1_g1_abi_and_stack :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Plastic_Edge_32), 32)
	testing.expect_value(t, align_of(Plastic_Edge_32), 32)
	testing.expect_value(t, size_of(Algebraic_Cell_32), 32)
	testing.expect_value(t, size_of(Plastic_Overlay_Slot_64), 64)
	testing.expect_value(t, size_of(Four_Clocks_64), 64)
	testing.expect_value(t, size_of(Syzygy_Core_State), 5504)
	testing.expect(t, size_of(Syzygy_Core_State) <= 32768, "core exceeds 32 KiB")
}

@(test)
test_syz1_g2_sync_and_4clocks :: proc(t: ^testing.T) {
	r := run_syz1_g2_sync()
	testing.expect(t, r.d18_e_signed < 0, "d=18 must preserve negative polarity")
	testing.expect_value(t, r.d18_m_overlap, u64(46))
	testing.expect(t, r.unfloored_picked_d != 18, "unfloored should be hijacked by lucky d=62 tail")
	testing.expect_value(t, r.floored_picked_d, u32(18))
	testing.expect_value(t, r.belnap_m_after_mask, u64(38))
	testing.expect_value(t, r.belnap_n_contested, u64(4))
	testing.expect_value(t, r.echo_witness_count, u32(1))
	testing.expect_value(t, r.echo_pe_writes, u32(1))
	testing.expect_value(t, r.lag0_e_signed, i64(64))
	testing.expect(t, r.lag0_wire_blocked, "lag-0 K_ij==0 must be blocked")
	testing.expect(t, r.sigma_t_write_refused, "Sigma^T must be read-only")
}

@(test)
test_syz1_g3_halting :: proc(t: ^testing.T) {
	r := run_syz1_g3_dctm()
	testing.expect(t, r.p2_prog_ticks == 3 && r.p2_prog_reason == .Ring_Cycle, "P2 ring halt")
	testing.expect(t, r.p11_ring_ticks == 6 && r.p11_ring_reason == .Budget_Exhausted, "P11 ring exhaust")
	testing.expect(t, r.p11_prog_ticks == 3 && r.p11_prog_reason == .Thought_Stall_No_Progress, "P11 progress halt")
	testing.expect(t, r.ctr_ring_ticks == 6 && r.ctr_ring_reason == .Budget_Exhausted, "ctr ring exhaust")
	testing.expect(t, r.ctr_prog_ticks == 3 && r.ctr_prog_reason == .Thought_Stall_No_Progress, "ctr progress halt")
	testing.expect(t, r.solver_prog_ticks == 4 && r.solver_prog_reason == .Settled, "4-tick solver")
	testing.expect(t, r.plateau_prog_ticks == 4 && r.plateau_prog_reason == .Settled, "1-tick plateau safe")
}

@(test)
test_syz1_g4_g5_g6_factorial_and_echo :: proc(t: ^testing.T) {
	eb := run_syz1_g5_echo_basin()
	testing.expect_value(t, eb.naive_net, i64(-240))
	testing.expect_value(t, eb.anchored_net, i64(336))
	testing.expect_value(t, eb.exited_at_ep, 48)

	fc := run_syz1_g6_factorial()
	testing.expect(t, fc.overlay_contention_ok, "overlay contention failed")
	testing.expect(t, fc.ambig_locks_blocked >= 1000, "ambig locks blocked < 1000")
	uvs := fc.stats[int(Rival_Id.SYZYGY_UniqueVS_10)]
	fm  := fc.stats[int(Rival_Id.SYZYGY_FirstMatch_10)]
	tr  := fc.stats[int(Rival_Id.Thinker_Rememberer_5)]
	fp  := fc.stats[int(Rival_Id.FixedP_1KiB_8)]
	fl  := fc.stats[int(Rival_Id.FlatPe_NoProbeShield)]
	testing.expect_value(t, uvs.secA_p2, uvs.total_ep / 2)
	testing.expect(t, uvs.joint4 * 100 / uvs.total_ep >= fm.joint4 * 100 / fm.total_ep + 30, "UniqueVS vs FirstMatch")
	testing.expect(t, uvs.joint4 * 100 / uvs.total_ep >= tr.joint4 * 100 / tr.total_ep + 35, "UniqueVS vs Thinker_Rememberer")
	testing.expect(t, uvs.secB_p2 * 100 / (3 * (uvs.total_ep / 2)) >= fp.secB_p2 * 100 / (3 * (fp.total_ep / 2)) + 30, "UniqueVS vs FixedP SecB_P2")
	testing.expect(t, uvs.joint4 > fl.joint4, "3-lane vs FlatPe")
}

@(test)
test_syz1_g7_cold_h_and_lacey :: proc(t: ^testing.T) {
	tmp := "G:\\syzygy-target\\unit_cold_h_tmp"
	img := syz_build_export_image()
	wr := syz_cold_h_write(tmp, &img)
	defer if os.exists(tmp) { _ = os.remove_all(tmp) }
	testing.expect(t, wr.ok, "Cold-H write failed")
	rd := syz_cold_h_extract_verify(tmp)
	testing.expect(t, rd.ok && rd.pe_zeroed, "Cold-H extract failed")
	testing.expect_value(t, rd.reopen_payload_bytes, u64(0))
	testing.expect_value(t, rd.reopen_payload_sha_checks, u64(0))
	testing.expect_value(t, rd.state_digest_hex, wr.state_digest_hex)
	lr := rd.lacey
	testing.expect_value(t, lr.i2_ret_num, lr.i2_ret_den)
	testing.expect(t, lr.i2_fut_num * 100 / lr.i2_fut_den >= 75, "I2 L_future >= 75%")
	testing.expect(t, lr.i1_fut_num * 100 / lr.i1_fut_den < 15, "I1 L_future < 15%")
	testing.expect(t, lr.i2_ret_num > lr.i0_ret_num, "I2 beats I0 on Retention")
}

@(test)
test_syz1_g8_zero_warm_allocs_256_cycles :: proc(t: ^testing.T) {
	clk := Four_Clocks_64{e_event = 1, last_sync_e = 0}
	ring: [8]u64
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = prev }

	acc: u64 = 0
	for cyc in 0..<256 {
		sc := sync_counts_lag(0xAAAA_BBBB_CCCC_DDDD, 0x5555_4444_3333_2222, ~u64(0), 0x1234_5678_9ABC_DEF0, 0xEDCB_A987_6543_210F, ~u64(0), 18)
		tk, rs := run_thought_loop(.Solver_4_Tick, 6, true, &ring)
		clk.e_event = u64(cyc + 2)
		fw := sync_admit_pe_write(.Sigma_E_Event, &clk, 18, 1)
		acc += sc.m_overlap + u64(tk) + u64(rs) + u64(fw)
	}
	testing.expect(t, acc > 0, "warm loop smoke")
	testing.expect_value(t, track.total_allocation_count, i64(0))
	testing.expect_value(t, track.total_free_count, i64(0))
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}
