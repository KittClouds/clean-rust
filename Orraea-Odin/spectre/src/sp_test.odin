package spectre

import "core:mem"
import "core:testing"

@(test)
test_sp_g1_clifford_1000_exact_i8 :: proc(t: ^testing.T) {
	// 1,000 random Real-Clifford gates ({H, X, Z, CX}) on n = 4:
	// MUST maintain exact ||psi||^2 == 2^p2, max p2 <= 4, max |amp| <= 1 (i8 bound!).
	s := sp_init_basis(4, 0)
	rng := sp_trng_seed(20261222)
	max_p2 := u8(0)
	max_abs := i16(0)
	for _ in 0 ..< 1000 {
		kind := sp_trng_range(&rng, 4)
		q1 := u8(sp_trng_range(&rng, 4))
		q2 := u8((int(q1) + 1 + sp_trng_range(&rng, 3)) & 3)
		ok := false
		switch kind {
		case 0: ok = sp_apply_h(&s, q1)
		case 1: ok = sp_apply_x(&s, q1)
		case 2: ok = sp_apply_z(&s, q1)
		case 3: ok = sp_apply_cx(&s, q1, q2)
		}
		testing.expect(t, ok, "Clifford gate norm check failed")
		if s.p2_norm > max_p2 { max_p2 = s.p2_norm }
		for i in 0 ..< 16 {
			a := s.amp[i] if s.amp[i] >= 0 else -s.amp[i]
			if a > max_abs { max_abs = a }
		}
	}
	testing.expect_value(t, s.norm_viols, u16(0))
	testing.expect(t, max_p2 <= 4, "Real-Clifford p2 exceeded 4")
	testing.expect(t, max_abs <= 1, "Real-Clifford amp exceeded 1")
}

@(test)
test_sp_g2_grover_and_bell_exact :: proc(t: ^testing.T) {
	b := sp_run_matched_baselines()
	testing.expect_value(t, b.norm_viols, u32(0))
	testing.expect_value(t, b.bell_spectre_ok, u32(4))
	// n=3 exact: 25/32, 121/128, 169/512
	testing.expect_value(t, b.grover3_it_num[0], u64(25))
	testing.expect_value(t, b.grover3_it_den[0], u64(32))
	testing.expect_value(t, b.grover3_it_num[1], u64(121))
	testing.expect_value(t, b.grover3_it_den[1], u64(128))
	testing.expect_value(t, b.grover3_it_num[2], u64(169))
	testing.expect_value(t, b.grover3_it_den[2], u64(512))
	// n=4 exact: 121/256, 3721/4096, 63001/65536, 609961/1048576
	testing.expect_value(t, b.grover4_it_num[0], u64(121))
	testing.expect_value(t, b.grover4_it_den[0], u64(256))
	testing.expect_value(t, b.grover4_it_num[1], u64(3721))
	testing.expect_value(t, b.grover4_it_den[1], u64(4096))
	testing.expect_value(t, b.grover4_it_num[2], u64(63001))
	testing.expect_value(t, b.grover4_it_den[2], u64(65536))
	testing.expect_value(t, b.grover4_it_num[3], u64(609961))
	testing.expect_value(t, b.grover4_it_den[3], u64(1048576))
}

@(test)
test_sp_g3_forge_manifolds_and_saturation :: proc(t: ^testing.T) {
	core := new(Spectre_Core); defer free(core)
	b2, r2, _ := sp_run_forge_n2(core)
	testing.expect_value(t, b2.manifold_size, u32(24))
	testing.expect_value(t, r2.n_candidates, u32(56))
	testing.expect(t, r2.admitted, "n=2 Bell macro should be admitted")
	testing.expect(t, r2.src0_max_d <= 3 && r2.all_max_d <= 4, "n=2 Bell macro should cut src0 max_d 5->3 and all_max_d 5->4")

	b3, rds := sp_run_forge_n3(core)
	testing.expect_value(t, b3.manifold_size, u32(240))
	testing.expect_value(t, rds[0].n_candidates, u32(210))
	testing.expect(t, rds[0].admitted, "n=3 Round 1 should admit")
	testing.expect(t, rds[1].admitted, "n=3 Round 2 should admit")
	testing.expect(t, !rds[2].admitted, "n=3 Round 3 should halt under c_gate=1/20!")
}

@(test)
test_sp_g0_zero_warm_allocs_10000 :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	s := sp_init_basis(4, 0, 20)
	// Warmup
	_ = sp_apply_h(&s, 0); _ = sp_apply_cx(&s, 0, 1); _ = sp_apply_x(&s, 2); _ = sp_apply_z(&s, 3)

	base_allocs := track.total_allocation_count
	for i in 0 ..< 10000 {
		switch i & 3 {
		case 0: _ = sp_apply_h(&s, u8(i & 3))
		case 1: _ = sp_apply_cx(&s, u8(i & 3), u8((i + 1) & 3))
		case 2: _ = sp_apply_x(&s, u8((i + 2) & 3))
		case 3: _ = sp_apply_z(&s, u8((i + 3) & 3))
		}
	}
	testing.expect_value(t, s.norm_viols, u16(0))
	testing.expect_value(t, track.total_allocation_count - base_allocs, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}
