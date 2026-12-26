package synaptogenesis_a002

import "core:mem"
import "core:testing"
import attn "../../attention/src"

@(test)
test_sg2_abi_and_zero_warm_allocs :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Sg2_Receipt_64) == 64 && align_of(Sg2_Receipt_64) == 64)
	testing.expect(t, size_of(Gda2_Sparse_32) == 360)
	testing.expect(t, size_of(Gda2_Sparse_64) == 712)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	ch := Sg2_Chain{}
	base := track.total_allocation_count
	for i in 0..<10000 {
		_ = sg2_emit(&ch, 0, 1, 0, 0, u64(i), 0, 712, 32, 0, 100, 100)
	}
	testing.expect(t, track.total_allocation_count == base)
	testing.expect(t, len(track.bad_free_array) == 0)
}

@(test)
test_sg2_catch1_sparse_vs_dense_exact_parity :: proc(t: ^testing.T) {
	dense_s: [CR_M * CR_CLS]i64
	sp_s: Gda2_Sparse_64
	k_val := [CR_ACT]i64{Q20_HALF, Q20_HALF, Q20_HALF, Q20_HALF}
	rng := u64(0x5A25_0001)
	q_buf: [CR_M]i64; k_buf: [CR_M]i64; v_buf: [CR_CLS]i64
	a_buf: [CR_M]i64; b_buf: [CR_M]i64; w_buf: [CR_CLS]i64
	e_buf: [CR_M]i64; r_buf: [CR_CLS]i64; z_buf: [CR_CLS]i64; o_buf: [CR_CLS]i64

	// Run 200 steps on 2 keys (<= 64 active entries -> fits inside Gda2_Sparse_64 with 0 evictions!)
	for _ in 0..<200 {
		kid := int(sg2_sm64(&rng) & 1)
		ki := sg2_key_indices(kid)
		want := int(sg2_sm64(&rng) & 7)
		for i in 0..<CR_M {
			q_buf[i] = 0; k_buf[i] = 0
			a_buf[i] = Q20_ONE - (Q20_ONE >> 5)
			b_buf[i] = Q20_ONE
		}
		for c in 0..<CR_CLS {
			v_buf[c] = Q20_ONE if c == want else 0
			w_buf[c] = Q20_ONE
		}
		for j in 0..<CR_ACT {
			q_buf[int(ki[j])] = Q20_HALF
			k_buf[int(ki[j])] = Q20_HALF
		}
		inp := attn.GDA2_Step_Inputs{q = q_buf[:], k = k_buf[:], v = v_buf[:], alpha = a_buf[:], b = b_buf[:], w = w_buf[:]}
		_ = attn.attn_gda2_step_q20(dense_s[:], CR_M, CR_CLS, inp, e_buf[:], r_buf[:], z_buf[:], o_buf[:])
		ok := sg2_gda2_sparse_step_q20(&sp_s, ki[:], k_val[:], &v_buf, &a_buf, &b_buf, &w_buf, false)
		testing.expect(t, ok)
		l1, mm := sg2_sp_diff_dense(&sp_s, &dense_s)
		testing.expect(t, l1 == 0 && mm == 0)
	}
	testing.expect(t, sp_s.cnt <= SP64_CAP && sp_s.overflow == 0)
}

@(test)
test_sg2_catch3_cryostasis_invariance :: proc(t: ^testing.T) {
	decay_drift, pinned_drift := sg2_verify_cryostasis_invariance()
	// Catch 3 proved: b=w=0 ALONE decays (drift > 0); pinning alpha=Q20_ONE gives EXACT 0 drift!
	testing.expect(t, decay_drift > 0)
	testing.expect(t, pinned_drift == 0)
}

@(test)
test_sg2_residual_crystallization :: proc(t: ^testing.T) {
	rep := sg2_run_residual_crucible(.RES_CRYSTALLIZE, 0xA1CA_0001)
	testing.expect(t, rep.factors_cryst >= 1)
	testing.expect(t, rep.l1_drop > 0)
	testing.expect(t, rep.res_nz_after < rep.res_nz_before)
}
