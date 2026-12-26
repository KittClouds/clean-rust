package aether_mnemosyne

import "core:mem"
import "core:testing"

@(test)
test_abi_and_core_budget :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Aether_Region_64) == 64 && align_of(Aether_Region_64) == 64, "Region64")
	testing.expect(t, size_of(FOEM_Factor_32) == 32 && align_of(FOEM_Factor_32) == 16, "Factor32")
	testing.expect(t, size_of(Aether_Receipt_64) == 64 && align_of(Aether_Receipt_64) == 64, "Receipt64")
	testing.expect(t, size_of(AM_Fast_Op_16) == 16 && align_of(AM_Fast_Op_16) == 16, "FastOp16")
	testing.expect(t, size_of(AM_Mother_64) == 64 && align_of(AM_Mother_64) == 64, "Mother64")
	testing.expect(t, size_of(Aether_Core) <= 32768, "Aether_Core <= 32 KiB")
	m := am_make_mother()
	testing.expect(t, m.vitalis_quarantined == 1 && m.ocellus_slots_used == 0, "Mother guards")
}

@(test)
test_foem_delta_overwrite :: proc(t: ^testing.T) {
	core := new(Aether_Core); defer free(core)
	r := am_run_foem_bench(core)
	testing.expect(t, !r.overflow_detected, "no i16 overflow in m_del")
	testing.expect(t, u64(r.overwrite_del_hits) * 100 >= u64(r.overwrite_total) * 96, "Sigma1+ >= 96% overwrite")
	testing.expect(t, u64(r.overwrite_heb_hits) * 100 < u64(r.overwrite_total) * 60, "Sigma1 cancels")
}

@(test)
test_spectral_fwht_and_neg_ctrl :: proc(t: ^testing.T) {
	core := new(Aether_Core); defer free(core)
	r := am_run_spectral_bench(core)
	testing.expect(t, r.fwht_involution_mismatches == 0, "FWHT H^2 == d*I")
	testing.expect(t, r.max_abs_diag <= 32767, "wht_diag fits i16 (128 B)")
	testing.expect(t, u64(r.struct_s3_hits) * 100 >= u64(r.struct_total_bits) * 80, "Sigma3 >= 80% XOR-conv")
	testing.expect(t, r.rand_s1p_hits > r.rand_s3_hits, "negative ctrl: dense > diag on random")
}

@(test)
test_field_witness_and_lattice :: proc(t: ^testing.T) {
	core := new(Aether_Core); defer free(core)
	f := am_run_compositional_field(core)
	testing.expect(t, f.ops_recovered == 4 && f.s4_exact == 256 && f.s0_exact == 0 && f.norm_viols == 0, "Sigma4A 256/256")
	w := am_run_recurrent_bench(core)
	testing.expect(t, w.tri_valid_ok >= 122 && w.tri_bogus_abst >= 126 && w.ungov_bogus_abst == 0 && w.s0_hop3_ok == 0, "Sigma4B tri-hop witness")
	testing.expect(t, w.ho_tri_valid_ok * 100 >= w.ho_total * 95 && w.ho_tri_bogus_abs * 100 >= w.ho_total * 98, "Sigma4B held-out 128-seed tri-hop")
	l := am_run_lattice_bench(core)
	testing.expect(t, l.stale_ops_leaked == 0 && l.stale_ops_rejected == 32 && l.echo_poisons_blocked == 32 && l.dormant_region_bytes == 0 && l.norm_viols == 0, "AM-G5 lattice")
}

@(test)
test_zero_warm_allocs_10k_ops :: proc(t: ^testing.T) {
	core := new(Aether_Core); defer free(core)
	reg := Aether_Region_64{n_qubits = 3, p2_norm = 0, amp = {1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}}
	op := AM_Fast_Op_16{op_id = 1, gate_len = 2, n_qubits = 3, gates = {am_enc_1q(AM_G_H, 0), am_enc_cx(0, 1), 0, 0, 0, 0, 0, 0}}
	raw: [AM_D]i64

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	for i in 0 ..< 10_000 {
		if (i & 3) == 0 {
			_ = am_apply_fast_op(&reg, &op)
		} else {
			am_mdel_mul_vec(&core.m_del, u64(i), &raw)
		}
	}
	testing.expect(t, track.total_allocation_count == 0, "0 warm allocs")
	testing.expect(t, len(track.allocation_map) == 0, "0 leaks")
	testing.expect(t, len(track.bad_free_array) == 0, "0 bad frees")
}
