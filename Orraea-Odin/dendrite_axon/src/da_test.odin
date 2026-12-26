package dendrite_axon

import "core:mem"
import "core:testing"

@(test)
test_abi_and_mother :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Axon_Event_64) == 64 && align_of(Axon_Event_64) == 64, "Event64")
	testing.expect(t, size_of(Axon_Route_8) == 8 && align_of(Axon_Route_8) == 8, "Route8")
	testing.expect(t, size_of(Axon_Window_16) == 16 && align_of(Axon_Window_16) == 16, "Window16")
	testing.expect(t, size_of(Axon_Credit_8) == 8 && align_of(Axon_Credit_8) == 8, "Credit8")
	testing.expect(t, size_of(Axon_Lineage_16) == 16 && align_of(Axon_Lineage_16) == 16, "Lineage16")
	testing.expect(t, size_of(Dendrite_Slot_32) == 32 && align_of(Dendrite_Slot_32) == 16, "Slot32")
	testing.expect(t, size_of(DA_Mother_64) == 64 && align_of(DA_Mother_64) == 64, "Mother64")
	m := da_make_mother()
	testing.expect(t, m.ocellus_slots_used == 0 && m.zero_float_locked == 1, "Mother anchors")
}

@(test)
test_exact_i128_gram_schmidt :: proc(t: ^testing.T) {
	basis := new(DA_GS_Basis); defer free(basis)
	proj: [128]i128
	max_dot := da_verify_exact_gs_orth(basis, proj[:])
	testing.expect(t, max_dot == 0, "Exact i128 Gram-Schmidt MUST have 0 dot product error!")
}

@(test)
test_axon_suite_all_gates :: proc(t: ^testing.T) {
	r := da_run_axon_suite()
	testing.expect(t, r.ring_deadlocks == 0, "ring deadlocks == 0")
	testing.expect(t, r.ring_delivered == r.ring_injected, "ring delivered == injected")
	testing.expect(t, r.ring_dropped == 0 && r.ring_cred_viols == 0, "zero drops/cred viols")
	testing.expect(t, r.ring_ctrl_delivered == r.ring_ctrl_injected, "all ctrl delivered")
	testing.expect(t, r.rr_sparse_delivered == r.rr_sparse_injected && r.rr_max_sparse_wait <= 20, "P3b RR")
	testing.expect(t, r.rr_ctrl_delivered == 160 && r.rr_max_ctrl_wait <= 2, "P3b ctrl")
	testing.expect(t, r.wrap_accepted == 2048 && r.wrap_retries == 0 && r.wrap_final_base == 0x600, "RFC1982 wrap")
	testing.expect(t, r.lin_echo_blocked == 32 && r.lin_overflow_abst == 32 && r.lin_diamond_ret_ok == 32, "Lineage64")
}

@(test)
test_sleep_confirm_inv_and_prune :: proc(t: ^testing.T) {
	probes := da_make_canon_probes()
	r_full := da_run_sleep_arm(3, 8, probes[:])
	testing.expect(t, r_full.inv_spawns == 0, "confirm_inv closes InvFlip leak on 8-seed smoke")
	testing.expect(t, r_full.dormant_bytes == 0, "zero dormant data bytes")
}

@(test)
test_zero_warm_allocs_10k_ops :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	bus: Axon_Live_Bus
	_ = da_bus_graft(&bus, 0, 1)
	slot := Dendrite_Slot_32{gen_id = 1}
	slot.m1[0] = 10; slot.m1[1] = 10; slot.m1[2] = 10
	for i in 0 ..< 10_000 {
		p := da_pred_m1_slot(&slot, u16(i & 0xFFF), true)
		_, _ = da_bus_send(&bus, 0, 1, p, false, 0, false, 0)
	}
	testing.expect(t, track.total_allocation_count == 0, "0 warm allocs")
	testing.expect(t, len(track.allocation_map) == 0, "0 leaks")
	testing.expect(t, len(track.bad_free_array) == 0, "0 bad frees")
}
